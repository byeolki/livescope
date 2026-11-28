"""Offline causal evaluation SC9 (design 03 section 9, 06): ablate the top-mass feature with its full column
and compare against a control matched on mass and active patches (random-direction fallback)."""
from __future__ import annotations

import numpy as np
import torch

from livescope_ml.ablation import causal_batch

EXAMPLE_PAIRS = 10
TARGET_SHARE = 0.80
TARGET_MEDIAN_MARGIN = 0.05


def image_causal_record(tail: torch.nn.Module, residual: torch.Tensor, z: torch.Tensor, decoder_raw: torch.Tensor,
                        dense: torch.Tensor, seed: int) -> dict:
    """One image: class c from the unedited row, probability drops of c for the ablation and the control."""
    batch = causal_batch(residual, z, decoder_raw, dense, seed=seed)
    probs = torch.softmax(tail(batch.residual).float(), -1)
    c = int(probs[0].argmax())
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


def _dist(values: np.ndarray) -> dict:
    if values.size == 0:
        return {}
    return {q: float(np.percentile(values, int(q[1:]))) for q in ("p10", "p25", "p50", "p75", "p90")}


def summarise(records: list[dict], classes: list[str]) -> dict:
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
        "targets": {"share_feature_beats_control": TARGET_SHARE, "median_margin": TARGET_MEDIAN_MARGIN},
        "examples": examples,
    }
    summary["pass"] = (summary["share_feature_beats_control"] >= TARGET_SHARE
                       and summary["margin"]["median"] >= TARGET_MEDIAN_MARGIN)
    return summary
