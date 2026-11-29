"""SAE evaluation metrics (design 03 section 6). Pure functions over activations; accumulation over chunks."""
from __future__ import annotations

from dataclasses import dataclass, field

import numpy as np
import torch
import torch.nn.functional as F

from livescope_ml.config import SAEConfig
from livescope_ml.sae import MatryoshkaBatchTopKSAE

DENSE_FREQUENCY = 0.15
TRAIN_DEAD_WINDOW_TOKENS = 10_000_000


def group_active_counts(z: torch.Tensor, config: SAEConfig) -> torch.Tensor:
    """[T, n_groups] number of active features per token in each group."""
    active = z > 0
    return torch.stack([active[:, s:e].sum(1) for s, e in config.group_ranges], dim=1)


def mass_outside_slots(z: torch.Tensor, config: SAEConfig) -> tuple[torch.Tensor, torch.Tensor]:
    """Per group: (total activation mass, mass not captured by the group's top-`slots` values), summed over tokens."""
    totals, outside = [], []
    for (s, e), slots in zip(config.group_ranges, config.slots):
        group = z[:, s:e]
        total = group.sum()
        kept = group.topk(slots, dim=1).values.sum()
        totals.append(total)
        outside.append(total - kept)
    return torch.stack(totals), torch.stack(outside)


def dead_mask(train_tokens_since_fired: torch.Tensor, held_out_fire_counts: torch.Tensor,
              window: int = TRAIN_DEAD_WINDOW_TOKENS) -> torch.Tensor:
    """Dead (gate SC4) = not fired in training over the last `window` tokens AND zero on the held-out tokens."""
    return (train_tokens_since_fired >= window) & (held_out_fire_counts == 0)


def percentile(values: np.ndarray, q: float) -> float:
    return float(np.percentile(values, q)) if values.size else 0.0


@dataclass
class Accumulator:
    """Streams token chunks; `summary()` gives EV per prefix, L0, per-group counts, overflow, frequencies."""

    config: SAEConfig
    sq_err: torch.Tensor = None  # type: ignore[assignment]
    tokens: int = 0
    sum_x: torch.Tensor = None  # type: ignore[assignment]
    sum_sq_x: torch.Tensor = None  # type: ignore[assignment]
    fire_counts: torch.Tensor = None  # type: ignore[assignment]
    mass_total: torch.Tensor = None  # type: ignore[assignment]
    mass_out: torch.Tensor = None  # type: ignore[assignment]
    overflow_tokens: torch.Tensor = None  # type: ignore[assignment]
    group_counts: list[np.ndarray] = field(default_factory=list)

    def __post_init__(self) -> None:
        n_groups = len(self.config.groups)
        self.sq_err = torch.zeros(n_groups, dtype=torch.float64)
        self.sum_x = torch.zeros(self.config.d_in, dtype=torch.float64)
        self.sum_sq_x = torch.zeros((), dtype=torch.float64)
        self.fire_counts = torch.zeros(self.config.d_sae, dtype=torch.long)
        self.mass_total = torch.zeros(n_groups, dtype=torch.float64)
        self.mass_out = torch.zeros(n_groups, dtype=torch.float64)
        self.overflow_tokens = torch.zeros(n_groups, dtype=torch.long)

    def add(self, x_n: torch.Tensor, z: torch.Tensor, recons: list[torch.Tensor]) -> None:
        # Per-chunk reductions run in float32 where the activations live (CUDA or MPS, which has no float64);
        # only the small sums move to the CPU, where they accumulate in float64.
        x = x_n.float()
        self.sum_x += x.sum(0).cpu().double()
        self.sum_sq_x += x.pow(2).sum().cpu().double()
        self.tokens += x_n.shape[0]
        for i, r in enumerate(recons):
            self.sq_err[i] += (x - r.float()).pow(2).sum().cpu().double()
        self.fire_counts += (z > 0).sum(0).cpu()
        counts = group_active_counts(z, self.config)
        self.group_counts.append(counts.cpu().numpy())
        self.overflow_tokens += (counts > torch.tensor(self.config.slots, device=counts.device)).sum(0).cpu()
        total, outside = mass_outside_slots(z, self.config)
        self.mass_total += total.float().cpu().double()
        self.mass_out += outside.float().cpu().double()

    def summary(self) -> dict:
        # sum ||x - mean||^2 = sum ||x||^2 - n ||mean||^2
        mean = self.sum_x / self.tokens
        total_var = self.sum_sq_x - self.tokens * mean.pow(2).sum()
        ev = (1 - self.sq_err / total_var).tolist()
        counts = np.concatenate(self.group_counts)
        frequency = self.fire_counts.double() / self.tokens
        groups = []
        for g, slots in enumerate(self.config.slots):
            c = counts[:, g]
            groups.append({
                "slots": slots, "l0": float(c.mean()), "active_p50": percentile(c, 50), "active_p95": percentile(c, 95),
                "active_max": int(c.max()) if c.size else 0,
                "overflow_patch_share": float(self.overflow_tokens[g]) / self.tokens,
                "overflow_mass_share": float(self.mass_out[g] / self.mass_total[g]) if self.mass_total[g] > 0 else 0.0,
            })
        return {
            "tokens": self.tokens, "ev": ev, "l0": float(counts.sum(1).mean()), "groups": groups,
            "dense_fraction": float((frequency > DENSE_FREQUENCY).double().mean()),
            "never_fired_fraction": float((self.fire_counts == 0).double().mean()),
        }


@torch.no_grad()
def evaluate_tokens(sae: MatryoshkaBatchTopKSAE, tokens: torch.Tensor, chunk: int = 16384,
                    device: torch.device = torch.device("cpu")) -> tuple[dict, torch.Tensor]:
    """Metrics over raw-space tokens with inference sparsity. Returns (summary, per-feature fire counts)."""
    sae = sae.to(device).eval()
    acc = Accumulator(sae.config)
    for start in range(0, tokens.shape[0], chunk):
        x_n = sae.normalize(tokens[start:start + chunk].to(device).float())
        z = sae.encode(x_n)
        acc.add(x_n, z, sae.decode_prefixes(z))
    return acc.summary(), acc.fire_counts


def dead_summary(sae_config: SAEConfig, train_since: torch.Tensor, held_out_counts: torch.Tensor) -> dict:
    dead = dead_mask(train_since.cpu(), held_out_counts.cpu())
    return {"dead": float(dead.double().mean()),
            "dead_group": [float(dead[s:e].double().mean()) for s, e in sae_config.group_ranges]}


@torch.no_grad()
def classifier_agreement(tail: torch.nn.Module, residual: torch.Tensor, patches_replacement: torch.Tensor,
                         n_prefix: int = 5) -> dict:
    """SC13: replace patch tokens (keep CLS + registers), run the tail; top-1 agreement and mean KL(orig || new)."""
    edited = torch.cat([residual[:, :n_prefix], patches_replacement.to(residual.dtype)], dim=1)
    original, new = tail(residual), tail(edited)
    log_p, log_q = F.log_softmax(original.float(), -1), F.log_softmax(new.float(), -1)
    kl = (log_p.exp() * (log_p - log_q)).sum(-1)
    return {"images": residual.shape[0], "top1_agreement": float((original.argmax(-1) == new.argmax(-1)).float().mean()),
            "mean_kl": float(kl.mean())}


@torch.no_grad()
def sae_reconstruction_raw(sae: MatryoshkaBatchTopKSAE, patches: torch.Tensor) -> torch.Tensor:
    """Patch tokens [B, N, d] -> their full-dictionary SAE reconstruction in raw (un-normalised) space."""
    x_n = sae.normalize(patches.float())
    return sae.denormalize(sae.decode(sae.encode(x_n)))
