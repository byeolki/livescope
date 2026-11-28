"""Python port of the app's single-frame rail and Map rules (design 05 sections 5.1, 5.3; no EMA) and the
SC12 zoom check (design 03 section 10). Pure functions over one image's activations."""
from __future__ import annotations

from dataclasses import dataclass
from enum import Enum

import numpy as np

RAIL_SLOTS = 5
SCORE_CAP = 1.5
NO_FEATURE = -1


class Level(Enum):
    COARSE = 0
    MID = 1
    FINE = 2


# (reserved group, reserved count, groups allowed in open slots)
LEVEL_RULES = {
    Level.COARSE: (None, 0, (0,)),
    Level.MID: (1, 3, (0, 1)),
    Level.FINE: (2, 3, (0, 1, 2)),
}


@dataclass(frozen=True)
class Rail:
    features: list[int]  # up to 5 feature ids in slot order
    reserved: list[bool]  # whether each slot is a reserved (newest-group) slot


def slot_scores(slot_ids: np.ndarray, slot_values: np.ndarray, scale: np.ndarray, d_sae: int) -> np.ndarray:
    """s_f = (1 / N) * sum_p min(v_pf / scale_f, 1.5) with v from the top-k slots. slot_ids/values [N, slots]."""
    n = slot_ids.shape[0]
    valid = slot_values > 0
    ids, vals = slot_ids[valid], slot_values[valid]
    safe_scale = np.where(scale[ids] > 0, scale[ids], np.inf)
    contrib = np.minimum(vals / safe_scale, SCORE_CAP)
    return np.bincount(ids, weights=contrib, minlength=d_sae) / n


def build_rail(scores: np.ndarray, groups_of: np.ndarray, eligible: np.ndarray, level: Level) -> Rail:
    reserved_group, n_reserved, open_groups = LEVEL_RULES[level]
    usable = eligible & (scores > 0)
    chosen: list[int] = []
    reserved_flags: list[bool] = []
    if reserved_group is not None:
        pool = np.nonzero(usable & (groups_of == reserved_group))[0]
        for f in pool[np.argsort(-scores[pool], kind="stable")][:n_reserved]:
            chosen.append(int(f))
            reserved_flags.append(True)
    pool = np.nonzero(usable & np.isin(groups_of, open_groups))[0]
    for f in pool[np.argsort(-scores[pool], kind="stable")]:
        if len(chosen) >= RAIL_SLOTS:
            break
        if int(f) not in chosen:
            chosen.append(int(f))
            reserved_flags.append(False)
    return Rail(chosen, reserved_flags)


def map_dominant(z: np.ndarray, rail: Rail, scale: np.ndarray) -> np.ndarray:
    """Per patch: the rail feature with the strongest scaled exact activation, NO_FEATURE where none is active."""
    if not rail.features:
        return np.full(z.shape[0], NO_FEATURE)
    cols = z[:, rail.features] / np.where(scale[rail.features] > 0, scale[rail.features], np.inf)
    best = cols.argmax(1)
    dominant = np.array(rail.features)[best]
    return np.where(cols.max(1) > 0, dominant, NO_FEATURE)


def top5_by_score(scores: np.ndarray, groups_of: np.ndarray, eligible: np.ndarray, level: Level) -> set[int]:
    allowed = eligible & np.isin(groups_of, LEVEL_RULES[level][2]) & (scores > 0)
    pool = np.nonzero(allowed)[0]
    return {int(f) for f in pool[np.argsort(-scores[pool], kind="stable")][:RAIL_SLOTS]}


def image_zoom_metrics(z: np.ndarray, slot_ids: np.ndarray, slot_values: np.ndarray, scale: np.ndarray,
                       groups_of: np.ndarray, eligible: np.ndarray) -> dict:
    """Map change Coarse vs Fine (share of patches covered at either level whose dominant feature differs),
    Fine-only coverage (share of all patches whose Fine dominant is a G2 feature in a reserved slot), and the
    Coarse/Fine top-5 Jaccard under pure score ranking."""
    scores = slot_scores(slot_ids, slot_values, scale, z.shape[1])
    coarse = build_rail(scores, groups_of, eligible, Level.COARSE)
    fine = build_rail(scores, groups_of, eligible, Level.FINE)
    dom_c, dom_f = map_dominant(z, coarse, scale), map_dominant(z, fine, scale)
    covered = (dom_c != NO_FEATURE) | (dom_f != NO_FEATURE)
    change = float((dom_c != dom_f)[covered].mean()) if covered.any() else 0.0
    reserved_g2 = {f for f, r in zip(fine.features, fine.reserved) if r and groups_of[f] == 2}
    fine_only = float(np.isin(dom_f, list(reserved_g2)).mean()) if reserved_g2 else 0.0
    a = top5_by_score(scores, groups_of, eligible, Level.COARSE)
    b = top5_by_score(scores, groups_of, eligible, Level.FINE)
    jaccard = len(a & b) / len(a | b) if a | b else 1.0
    return {"map_change": change, "fine_only_coverage": fine_only, "top5_jaccard": jaccard,
            "coarse_rail": coarse.features, "fine_rail": fine.features}


def summarise(per_image: list[dict], ev: list[float] | None = None) -> dict:
    change = np.array([m["map_change"] for m in per_image])
    fine_only = np.array([m["fine_only_coverage"] for m in per_image])
    jaccard = np.array([m["top5_jaccard"] for m in per_image])
    summary = {
        "images": len(per_image),
        "map_change_median": float(np.median(change)), "fine_only_coverage_median": float(np.median(fine_only)),
        "top5_jaccard_median": float(np.median(jaccard)),
        "map_change_p25_p75": [float(np.percentile(change, 25)), float(np.percentile(change, 75))],
        "fine_only_coverage_p25_p75": [float(np.percentile(fine_only, 25)), float(np.percentile(fine_only, 75))],
        "eligibility": "interim: every non-dead, non-dense feature",
        "targets": {"map_change_median": 0.30, "fine_only_coverage_median": 0.10},
    }
    summary["pass"] = summary["map_change_median"] >= 0.30 and summary["fine_only_coverage_median"] >= 0.10
    if ev is not None:
        summary["ev"] = ev
    return summary
