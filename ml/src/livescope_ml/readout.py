"""Causal readouts of one image through either backend, for cross-checking the app:
- `pytorch`: what `demo-image` shows: PyTorch fp32 on CPU (backbone, SAE, top-k, tail).
- `coreml`: the exported contract models on the Mac: LiveScopeEncoder (CPU_AND_NE) -> LiveScopeTopK (CPU_ONLY) ->
  LiveScopeTail (CPU_AND_NE), fp16, as the app runs them.
Both use the same preprocessing: EXIF-upright, centre square crop, PIL Lanczos resize to the input size, 8-bit RGB;
ImageNet normalisation happens inside the model. The rail, ablated feature and control come from each backend's
own activations; ablation edits are built in fp32 from `W_dec / c` and cast to the tail's input precision."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import numpy as np
import torch

from livescope_ml.ablation import causal_batch
from livescope_ml.frames import FeatureTable
from livescope_ml.zoom import Level, build_rail, slot_scores

TOP_CLASSES = 5
ROWS = ("original", "ablated", "control")


@dataclass(frozen=True)
class Activations:
    residual: torch.Tensor  # [T, d] fp32
    z: torch.Tensor  # [N, F] fp32
    slot_ids: np.ndarray  # [N, sum(slots)] global ids
    slot_values: np.ndarray


def pytorch_activations(backbone, sae, topk, view01: torch.Tensor) -> Activations:
    from livescope_ml.backbone import N_PREFIX

    with torch.no_grad():
        residual = backbone(view01.unsqueeze(0))[0]
        z = sae.encode(sae.normalize(residual[N_PREFIX:]))
        *local, values = topk(z.unsqueeze(0))
    starts = [s for s, _ in sae.config.group_ranges]
    ids = np.concatenate([ix[0].numpy().astype(np.int64) + s for ix, s in zip(local, starts)], -1)
    return Activations(residual, z, ids, values[0].numpy())


def coreml_activations(encoder, topk_model, view_pil, groups: tuple[int, ...]) -> Activations:
    enc = encoder.predict({"image": view_pil})
    top = topk_model.predict({"z": enc["z"]})
    starts = (0, *groups[:-1])
    ids = np.concatenate([top[f"indices_g{g}"][0].astype(np.int64) + s for g, s in enumerate(starts)], -1)
    return Activations(torch.from_numpy(enc["residual"][0].astype(np.float32)),
                       torch.from_numpy(enc["z"][0].astype(np.float32)), ids, top["values"][0].astype(np.float32))


def readout(acts: Activations, table: FeatureTable, level: Level, decoder_raw: torch.Tensor, run_tail) -> dict:
    """`run_tail(residual [3, T, d] fp32) -> logits [3, 1000] fp32`."""
    scores = slot_scores(acts.slot_ids, acts.slot_values, table.scale, acts.z.shape[1])
    rail = build_rail(scores, table.groups_of, table.eligible, level)
    out = {"level": level.name.lower(), "rail": rail.features}
    if not rail.features:
        return out
    batch = causal_batch(acts.residual, acts.z, decoder_raw, torch.from_numpy(table.dense), seed=0,
                         feature=rail.features[0])
    probs = torch.softmax(torch.as_tensor(run_tail(batch.residual), dtype=torch.float32), -1).numpy()
    out.update(feature=batch.feature, control=batch.control, probs=probs)
    return out


def summarise_rows(entry: dict, classes: list[str]) -> dict:
    """JSON-friendly view: top classes per row plus the full original-top-1 probability in every row."""
    if "probs" not in entry:
        return {k: v for k, v in entry.items() if k != "probs"}
    probs = entry["probs"]
    c = int(probs[0].argmax())
    rows = {}
    for r, name in enumerate(ROWS):
        top = np.argsort(-probs[r])[:TOP_CLASSES]
        rows[name] = {"top": [[classes[i], round(float(probs[r, i]), 5)] for i in top],
                      "p_original_top1": round(float(probs[r, c]), 5)}
    return {"level": entry["level"], "rail": entry["rail"], "feature": entry["feature"], "control": entry["control"],
            "original_top1": classes[c], "rows": rows}


def compare(a: dict, b: dict) -> dict:
    """Max |p| difference over all 1000 classes per row; ablation rows only when both picked the same f and g."""
    if "probs" not in a or "probs" not in b:
        return {}
    same = a["feature"] == b["feature"] and a["control"] == b["control"]
    diff = np.abs(a["probs"] - b["probs"]).max(1)
    out = {"same_rail": a["rail"] == b["rail"], "same_feature_and_control": same,
           "max_abs_diff_original": round(float(diff[0]), 5)}
    if same:
        out["max_abs_diff_ablated"] = round(float(diff[1]), 5)
        out["max_abs_diff_control"] = round(float(diff[2]), 5)
        delta_a = a["probs"][0] - a["probs"][1:]
        delta_b = b["probs"][0] - b["probs"][1:]
        out["max_abs_diff_deltas"] = round(float(np.abs(delta_a - delta_b).max()), 5)
    return out
