"""Matryoshka BatchTopK sparse autoencoder (design 03 section 4). Pure torch; no I/O."""
from __future__ import annotations

from collections import deque

import torch
import torch.nn as nn

from livescope_ml.config import SAEConfig


class MatryoshkaBatchTopKSAE(nn.Module):
    """Encoder `a = ReLU((x_n - b_dec) @ W_enc + b_enc)`; BatchTopK while training, `a * (a > theta)` at inference.

    Inputs are expected in normalised space `x_n = c * (x - mu)`; `normalize`/`denormalize` map raw residuals.
    """

    def __init__(self, config: SAEConfig, seed: int = 0):
        super().__init__()
        self.config = config
        gen = torch.Generator().manual_seed(seed)
        w_dec = torch.randn(config.d_sae, config.d_in, generator=gen)
        w_dec = w_dec / w_dec.norm(dim=1, keepdim=True)
        self.W_dec = nn.Parameter(w_dec)
        self.W_enc = nn.Parameter(w_dec.t().clone())
        self.b_enc = nn.Parameter(torch.zeros(config.d_sae))
        self.b_dec = nn.Parameter(torch.zeros(config.d_in))
        self.register_buffer("theta", torch.tensor(0.0))
        self.register_buffer("norm_mu", torch.zeros(config.d_in))
        self.register_buffer("norm_c", torch.tensor(1.0))

    def normalize(self, x: torch.Tensor) -> torch.Tensor:
        return self.norm_c * (x - self.norm_mu)

    def denormalize(self, x_n: torch.Tensor) -> torch.Tensor:
        return x_n / self.norm_c + self.norm_mu

    def preactivations(self, x_n: torch.Tensor) -> torch.Tensor:
        return torch.relu((x_n - self.b_dec) @ self.W_enc + self.b_enc)

    def batch_topk(self, a: torch.Tensor, k: int | None = None) -> torch.Tensor:
        """Keep exactly B * k entries of `a` over the whole batch (ties broken by topk order)."""
        k = self.config.k if k is None else k
        flat = a.flatten()
        values, idx = flat.topk(k * a.shape[0], sorted=False)
        return torch.zeros_like(flat).scatter(0, idx, values).view_as(a)

    def encode_train(self, x_n: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor]:
        """Returns (pre-activations a, BatchTopK code z)."""
        a = self.preactivations(x_n)
        return a, self.batch_topk(a)

    def encode(self, x_n: torch.Tensor) -> torch.Tensor:
        """Inference sparsity with the global threshold theta."""
        a = self.preactivations(x_n)
        return a * (a > self.theta).to(a.dtype)

    def decode(self, z: torch.Tensor, prefix: int | None = None) -> torch.Tensor:
        m = self.config.d_sae if prefix is None else prefix
        return z[..., :m] @ self.W_dec[:m] + self.b_dec

    def decode_prefixes(self, z: torch.Tensor) -> list[torch.Tensor]:
        """Reconstructions for every Matryoshka prefix; partial sums are shared, so this costs one decode."""
        out = []
        recon = self.b_dec.expand(*z.shape[:-1], -1)
        for start, end in self.config.group_ranges:
            recon = recon + z[..., start:end] @ self.W_dec[start:end]
            out.append(recon)
        return out

    @torch.no_grad()
    def project_decoder_grad(self) -> None:
        """Remove the gradient component parallel to each unit-norm decoder row (call before the step)."""
        if self.W_dec.grad is None:
            return
        parallel = (self.W_dec.grad * self.W_dec).sum(dim=1, keepdim=True)
        self.W_dec.grad -= parallel * self.W_dec

    @torch.no_grad()
    def normalize_decoder(self) -> None:
        """Renormalise decoder rows to unit norm (call after the step)."""
        self.W_dec /= self.W_dec.norm(dim=1, keepdim=True)

    def decoder_raw_space(self) -> torch.Tensor:
        """Raw-space residual contribution per unit activation: `W_dec[f] / c` (catalog `decoder.f16`)."""
        return self.W_dec / self.norm_c


def smallest_kept(z: torch.Tensor) -> torch.Tensor:
    """Smallest positive activation kept in a BatchTopK code (the per-batch theta sample)."""
    positive = z[z > 0]
    return positive.min() if positive.numel() else torch.tensor(0.0, device=z.device)


class ThresholdEstimator:
    """theta = mean over the last `window` steps of each batch's smallest kept activation (BatchTopK paper rule)."""

    def __init__(self, window: int = 2000):
        self.samples: deque[float] = deque(maxlen=window)

    def update(self, z: torch.Tensor) -> None:
        self.samples.append(float(smallest_kept(z.detach())))

    @property
    def value(self) -> float:
        return sum(self.samples) / len(self.samples) if self.samples else 0.0
