"""Residual edits for the causal readout (design 06 section 2-3): exact single-feature ablation from a full
activation column, and the control matched on mass and spread with a random-direction fallback."""
from __future__ import annotations

from dataclasses import dataclass

import torch

from livescope_ml.backbone import N_PREFIX

MATCH_RATIO = (0.5, 2.0)


def ablate(residual: torch.Tensor, column: torch.Tensor, direction: torch.Tensor) -> torch.Tensor:
    """x'_p = x_p - z_pf * d_f on every patch token; CLS and registers untouched. residual [T, d], column [N]."""
    edited = residual.clone()
    edited[N_PREFIX:] -= column.unsqueeze(-1).to(residual.dtype) * direction.to(residual.dtype)
    return edited


def top_mass_feature(z: torch.Tensor, dense: torch.Tensor) -> int:
    """The non-dense feature with the largest total activation mass over the patches (z [N, F])."""
    mass = z.sum(0).masked_fill(dense, -1.0)
    return int(mass.argmax())


def matched_control(f: int, mass: torch.Tensor, count: torch.Tensor, dense: torch.Tensor,
                    candidates: torch.Tensor | None = None) -> int | None:
    """Active, non-dense g != f with mass and active-patch count both within 0.5x-2x of f's, nearest on mass.
    `candidates` (bool mask) further restricts g, e.g. to unrelated labelled features for SC9b."""
    lo, hi = MATCH_RATIO
    ok = (mass > 0) & ~dense
    if candidates is not None:
        ok &= candidates
    ok &= (mass >= lo * mass[f]) & (mass <= hi * mass[f])
    ok &= (count >= lo * count[f]) & (count <= hi * count[f])
    ok[f] = False
    if not ok.any():
        return None
    distance = (mass - mass[f]).abs().masked_fill(~ok, float("inf"))
    return int(distance.argmin())


def random_direction(like: torch.Tensor, seed: int) -> torch.Tensor:
    """Random direction with the same length as `like` (decoder rows all have length 1 / c)."""
    gen = torch.Generator().manual_seed(seed)
    r = torch.randn(like.shape[-1], generator=gen, dtype=torch.float32)
    return (r / r.norm() * like.float().cpu().norm()).to(device=like.device, dtype=like.dtype)


@dataclass(frozen=True)
class CausalBatch:
    residual: torch.Tensor  # [3, T, d]: original, ablated, control
    feature: int
    control: int | None  # None = random-direction fallback


def causal_batch(residual: torch.Tensor, z: torch.Tensor, decoder_raw: torch.Tensor, dense: torch.Tensor,
                 seed: int = 0, feature: int | None = None, control_candidates: torch.Tensor | None = None) -> CausalBatch:
    """Builds the tail's batch-3 input for one image. residual [T, d], z [N, F], decoder_raw [F, d]."""
    f = top_mass_feature(z, dense) if feature is None else feature
    mass, count = z.sum(0), (z > 0).sum(0).float()
    g = matched_control(f, mass, count, dense, control_candidates)
    ablated = ablate(residual, z[:, f], decoder_raw[f])
    if g is None:
        control = ablate(residual, z[:, f], random_direction(decoder_raw[f], seed))
    else:
        control = ablate(residual, z[:, g], decoder_raw[g])
    return CausalBatch(torch.stack([residual, ablated, control]), f, g)
