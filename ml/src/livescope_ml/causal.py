"""Offline causal evaluation (design 03 section 9, 06). SC9 (ADR-047): ablate the active non-dense feature with the
largest activation x gradient attribution to the predicted class's probability, with its full column, against a
control matched on mass and active patches (random-direction fallback). The R1 top-mass rule stays selectable.
SC9b: curated demo features, and a related versus a matched unrelated labelled feature (text judgement by a VLM)."""
from __future__ import annotations

import json
import re
from collections.abc import Callable, Sequence

import numpy as np
import torch

from livescope_ml.ablation import causal_batch, top_mass_feature
from livescope_ml.backbone import N_PREFIX

EXAMPLE_PAIRS = 10
TARGET_SHARE = 0.80
TARGET_MEDIAN_MARGIN = 0.05
TARGET_SHARE_SC9B = 0.70
RULES = ("attribution", "top-mass")


def class_attribution(tail: torch.nn.Module, residual: torch.Tensor, z: torch.Tensor,
                      decoder_raw: torch.Tensor) -> tuple[int, float, torch.Tensor]:
    """(c, p_c, A) with A_f = sum_p z_pf * (d_f . grad_{x_p} p_c) from one backward pass through the tail.
    Removing feature f changes p_c by -A_f to first order, so a large A_f predicts a large drop."""
    x = residual.detach().clone().requires_grad_(True)
    with torch.enable_grad():
        probs = torch.softmax(tail(x.unsqueeze(0)).float(), -1)[0]
        c = int(probs.argmax())
        grad = torch.autograd.grad(probs[c], x)[0][N_PREFIX:].float()
    contribution = grad @ decoder_raw.float().t()  # [N, F]: d_f . grad_p
    return c, float(probs[c].detach()), (z.float() * contribution).sum(0).detach()


def attribution_feature(attribution: torch.Tensor, z: torch.Tensor, dense: torch.Tensor) -> int | None:
    eligible = (z.sum(0) > 0) & ~dense
    if not eligible.any():
        return None
    return int(attribution.masked_fill(~eligible, float("-inf")).argmax())


def _readout(tail: torch.nn.Module, batch, z: torch.Tensor, c: int | None = None) -> dict:
    with torch.no_grad():
        probs = torch.softmax(tail(batch.residual).float(), -1)
    c = int(probs[0].argmax()) if c is None else c
    p = probs[:, c]
    f, g = batch.feature, batch.control
    mass, count = z.sum(0), (z > 0).sum(0)
    record = {
        "class": c, "p_original": float(p[0]), "drop_feature": float(p[0] - p[1]), "drop_control": float(p[0] - p[2]),
        "flip_feature": bool(probs[1].argmax() != c), "flip_control": bool(probs[2].argmax() != c),
        "feature": f, "control": g, "control_kind": "matched" if g is not None else "random_direction",
        "feature_mass": float(mass[f]), "feature_patches": int(count[f]),
    }
    if g is not None:
        record.update(control_mass=float(mass[g]), control_patches=int(count[g]))
    return record


def image_causal_record(tail: torch.nn.Module, residual: torch.Tensor, z: torch.Tensor, decoder_raw: torch.Tensor,
                        dense: torch.Tensor, seed: int, rule: str = "attribution") -> dict:
    """One image under the given feature-selection rule; drops of the predicted class c for f and the control."""
    if rule not in RULES:
        raise ValueError(f"unknown rule {rule!r}")
    extra = {}
    if rule == "attribution":
        c, _, attribution = class_attribution(tail, residual, z, decoder_raw)
        f = attribution_feature(attribution, z, dense)
        if f is None:
            f = top_mass_feature(z, dense)
        extra = {"attribution": float(attribution[f]), "attribution_rank_of_top_mass":
                 int((attribution > attribution[top_mass_feature(z, dense)]).sum())}
    else:
        f = top_mass_feature(z, dense)
    batch = causal_batch(residual, z, decoder_raw, dense, seed=seed, feature=f)
    return {"rule": rule, **_readout(tail, batch, z), **extra}


def demo_feature_records(tail: torch.nn.Module, residual: torch.Tensor, z: torch.Tensor, decoder_raw: torch.Tensor,
                         dense: torch.Tensor, features: Sequence[int], seed: int) -> list[dict]:
    """SC9b, curated path: every curated demo feature active in the image against its matched control."""
    active = z.sum(0) > 0
    out = []
    for i, f in enumerate(features):
        if active[f]:
            batch = causal_batch(residual, z, decoder_raw, dense, seed=seed * 1000 + i, feature=int(f))
            out.append(_readout(tail, batch, z))
    return out


def related_record(tail: torch.nn.Module, residual: torch.Tensor, z: torch.Tensor, decoder_raw: torch.Tensor,
                   dense: torch.Tensor, shown: torch.Tensor, related: Callable[[int], bool], seed: int) -> dict | None:
    """SC9b, labelled path: f = the related shown-label feature with the most mass; control = a matched shown-label
    feature judged unrelated (no random fallback: an image without such a pair is skipped and counted)."""
    mass = z.sum(0)
    candidates = [int(f) for f in torch.nonzero((mass > 0) & shown & ~dense).flatten()]
    rel = [f for f in candidates if related(f)]
    if not rel:
        return None
    f = max(rel, key=lambda k: float(mass[k]))
    unrelated = torch.zeros_like(shown)
    unrelated[[k for k in candidates if k not in rel]] = True
    batch = causal_batch(residual, z, decoder_raw, dense, seed=seed, feature=f, control_candidates=unrelated)
    if batch.control is None:
        return None
    return _readout(tail, batch, z)


JUDGE_PROMPT = ('An image classifier predicted the class "{class_name}". Is the visual concept "{label}" related to '
                'that class (part of it, typical of it, or usually seen with it)? Reply with JSON only: '
                '{{"related": true}} or {{"related": false}}')


def parse_related(text: str) -> bool | None:
    stripped = text.strip()
    fenced = re.fullmatch(r"```(?:json)?\s*(.*?)\s*```", stripped, flags=re.S)
    if fenced:
        stripped = fenced.group(1)
    try:
        obj = json.loads(stripped)
    except json.JSONDecodeError:
        return None
    if not isinstance(obj, dict) or set(obj) != {"related"} or not isinstance(obj["related"], bool):
        return None
    return obj["related"]


def judge_pairs(vlm, pairs: Sequence[tuple[str, str]]) -> dict[tuple[str, str], bool]:
    """Text-only VLM judgement of (label, class name) pairs, one retry; unparsed pairs count as unrelated."""
    from livescope_ml.label.vlm import Request, generate_with_retry

    unique = sorted(set(pairs))
    requests = [Request(f"judge-{i}", (), JUDGE_PROMPT.format(label=label, class_name=name), 16)
                for i, (label, name) in enumerate(unique)]
    result = generate_with_retry(vlm, requests, parse_related)
    return {pair: bool(result.parsed.get(f"judge-{i}", False)) for i, pair in enumerate(unique)}


def _dist(values: np.ndarray) -> dict:
    if values.size == 0:
        return {}
    return {q: float(np.percentile(values, int(q[1:]))) for q in ("p10", "p25", "p50", "p75", "p90")}


def summarise(records: list[dict], classes: list[str], target_share: float = TARGET_SHARE,
              require_margin: bool = True) -> dict:
    """SC9 passes on share and median margin; SC9b (require_margin=False) on share only (design 03 section 9)."""
    if not records:
        return {"images": 0, "pass": False}
    drop_f = np.array([r["drop_feature"] for r in records])
    drop_g = np.array([r["drop_control"] for r in records])
    margin = drop_f - drop_g
    matched = [r for r in records if r["control_kind"] == "matched"]
    mass_ratio = np.array([r["control_mass"] / r["feature_mass"] for r in matched]) if matched else np.array([])
    patch_ratio = np.array([r["control_patches"] / max(r["feature_patches"], 1) for r in matched]) if matched else np.array([])
    order = np.argsort(-margin)
    examples = []
    for i in order[:EXAMPLE_PAIRS]:
        r = dict(records[i])
        r["class_name"] = classes[r["class"]]
        examples.append(r)
    summary = {
        "images": len(records),
        "rule": records[0].get("rule", "top-mass"),
        "control_available_rate": len(matched) / max(len(records), 1),
        "drop_feature": {"median": float(np.median(drop_f)), **_dist(drop_f)},
        "drop_control": {"median": float(np.median(drop_g)), **_dist(drop_g)},
        "margin": {"median": float(np.median(margin)), **_dist(margin)},
        "share_feature_beats_control": float((drop_f > drop_g).mean()),
        "flip_rate_feature": float(np.mean([r["flip_feature"] for r in records])),
        "flip_rate_control": float(np.mean([r["flip_control"] for r in records])),
        "matched_mass_ratio": _dist(mass_ratio), "matched_patch_ratio": _dist(patch_ratio),
        "feature_mass": _dist(np.array([r["feature_mass"] for r in records])),
        "feature_patches": _dist(np.array([r["feature_patches"] for r in records], dtype=float)),
        "targets": {"share_feature_beats_control": target_share, "median_margin": TARGET_MEDIAN_MARGIN},
        "examples": examples,
    }
    summary["pass"] = summary["share_feature_beats_control"] >= target_share and (
        not require_margin or summary["margin"]["median"] >= TARGET_MEDIAN_MARGIN)
    return summary
