"""Streaming activations (design 03 section 3): views -> backbone -> sampled patch tokens -> shuffle ring buffer."""
from __future__ import annotations

from collections.abc import Iterator
from dataclasses import dataclass
from pathlib import Path

import torch

from livescope_ml.backbone import N_PREFIX, Backbone
from livescope_ml.data.loader import ViewDataset, view_loader
from livescope_ml.seeding import derive_seed

PATCHES_PER_VIEW = 128


@dataclass(frozen=True)
class StreamConfig:
    buffer_tokens: int = 4_001_792  # ~4M tokens, a whole number of 4,096-token batches
    batch_tokens: int = 4096
    patches_per_view: int = PATCHES_PER_VIEW
    views_per_forward: int = 64
    workers: int = 16
    seed: int = 0
    layers: tuple[int, ...] = ()  # empty: the backbone's own read layer; else tokens concatenate these layers


def encode_token_ids(epoch: torch.Tensor, image: torch.Tensor, patch: torch.Tensor) -> torch.Tensor:
    """One int64 per token: epoch (16 bits) | image index (32 bits) | patch index (16 bits)."""
    return (epoch.long() << 48) | (image.long() << 16) | patch.long()


class TokenProducer:
    """Endless chunks of (tokens [n, d], ids [n]) from augmented views, epoch after epoch."""

    def __init__(self, backbone: Backbone, paths: list[Path], config: StreamConfig, device: torch.device):
        self.backbone, self.paths, self.config, self.device = backbone, paths, config, device

    def chunks(self) -> Iterator[tuple[torch.Tensor, torch.Tensor]]:
        epoch = 0
        while True:
            dataset = ViewDataset(self.paths, self.backbone.input_size, self.config.patches_per_view,
                                  self.backbone.n_patches, self.config.seed, epoch)
            for views, patches, index in view_loader(dataset, self.config.views_per_forward, self.config.workers):
                yield self._tokens(views, patches, index, epoch)
            epoch += 1

    @torch.no_grad()
    def _tokens(self, views, patches, index, epoch):
        views = views.to(self.device, non_blocking=True)
        with torch.autocast(self.device.type, dtype=torch.bfloat16, enabled=self.device.type == "cuda"):
            if self.config.layers:
                residuals = self.backbone.forward_layers(views, self.config.layers)
                residual = torch.cat(residuals, dim=-1)
            else:
                residual = self.backbone(views)
        rows = residual[:, N_PREFIX:].float()
        patches = patches.to(self.device)
        picked = torch.gather(rows, 1, patches.unsqueeze(-1).expand(-1, -1, rows.shape[-1]))
        image = index.to(self.device).unsqueeze(1).expand_as(patches)
        ids = encode_token_ids(torch.full_like(patches, epoch), image, patches)
        return picked.reshape(-1, rows.shape[-1]), ids.reshape(-1)


class ShuffleBuffer:
    """Ring buffer of `capacity` tokens served in a random permutation of slots; each served slot is refilled
    with fresh tokens. Within one permutation (a fill cycle) every slot, hence every token, is served once.
    Tokens are stored in fp16 (4M tokens = 3.1 GB) and served as fp32."""

    def __init__(self, chunks: Iterator[tuple[torch.Tensor, torch.Tensor]], capacity: int, batch: int, seed: int,
                 device: torch.device):
        if capacity % batch:
            raise ValueError("buffer capacity must be a multiple of the batch size")
        self.chunks, self.capacity, self.batch, self.device = chunks, capacity, batch, device
        self.gen = torch.Generator(device="cpu").manual_seed(derive_seed("buffer", seed))
        self.pending: list[tuple[torch.Tensor, torch.Tensor]] = []
        self.pending_count = 0
        tokens, ids = self._take(capacity)
        self.tokens, self.ids = tokens, ids
        self.cycle = 0
        self._new_permutation()

    def _new_permutation(self) -> None:
        self.order = torch.randperm(self.capacity, generator=self.gen).to(self.device)
        self.cursor = 0

    def _take(self, n: int) -> tuple[torch.Tensor, torch.Tensor]:
        while self.pending_count < n:
            chunk = next(self.chunks)
            self.pending.append(chunk)
            self.pending_count += chunk[0].shape[0]
        tokens = torch.cat([c[0] for c in self.pending]).half()
        ids = torch.cat([c[1] for c in self.pending])
        rest_t, rest_i = tokens[n:], ids[n:]
        self.pending = [(rest_t, rest_i)] if rest_t.shape[0] else []
        self.pending_count = rest_t.shape[0]
        return tokens[:n], ids[:n]

    def next_batch(self) -> tuple[torch.Tensor, torch.Tensor]:
        if self.cursor >= self.capacity:
            self.cycle += 1
            self._new_permutation()
        slots = self.order[self.cursor:self.cursor + self.batch]
        self.cursor += self.batch
        batch_tokens, batch_ids = self.tokens[slots].float(), self.ids[slots].clone()
        fresh_t, fresh_i = self._take(self.batch)
        self.tokens[slots], self.ids[slots] = fresh_t, fresh_i
        return batch_tokens, batch_ids

    def __iter__(self):
        while True:
            yield self.next_batch()


def activation_stream(backbone: Backbone, paths: list[Path], config: StreamConfig, device: torch.device) -> ShuffleBuffer:
    chunks = TokenProducer(backbone.to(device).eval(), paths, config, device).chunks()
    return ShuffleBuffer(chunks, config.buffer_tokens, config.batch_tokens, config.seed, device)


def collect_tokens(buffer: ShuffleBuffer, n_tokens: int) -> torch.Tensor:
    """Draw about n_tokens from the stream (used once to fit the normalisation before training)."""
    batches = []
    while sum(b.shape[0] for b in batches) < n_tokens:
        batches.append(buffer.next_batch()[0])
    return torch.cat(batches)[:n_tokens]
