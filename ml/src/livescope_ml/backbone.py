"""DINOv2 ViT-S/14 with registers: fixed-size stem, truncation at a read layer, and the causal tail.

Token order everywhere is DINOv2's own (`prepare_tokens_with_masks`): CLS, 4 registers, then N patches
row-major from the top-left. Registers carry no position embedding.
"""
from __future__ import annotations

import warnings

import torch
import torch.nn as nn

from livescope_ml.paths import torch_home

HUB_REPO = "facebookresearch/dinov2"
BACKBONE_ID = "dinov2_vits14_reg"
PATCH = 14
D_MODEL = 384
N_REGISTERS = 4
N_PREFIX = 1 + N_REGISTERS
N_BLOCKS = 12
IMAGENET_MEAN = (0.485, 0.456, 0.406)
IMAGENET_STD = (0.229, 0.224, 0.225)


def load_classifier() -> nn.Module:
    """Hub classifier with the 1-layer linear head: input concat(final-norm CLS, mean final-norm patches).

    `layers=1` must be explicit; the hub default is the 4-layer head, which also reads CLS from blocks 8-9.
    """
    torch_home()
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")  # xFormers-not-available warnings from the hub code
        model = torch.hub.load(HUB_REPO, f"{BACKBONE_ID}_lc", layers=1, pretrained=True, trust_repo=True, verbose=False)
    return model.eval().requires_grad_(False)


def grid_side(input_size: int) -> int:
    if input_size % PATCH:
        raise ValueError(f"input size {input_size} is not a multiple of {PATCH}")
    return input_size // PATCH


def normalize(images01: torch.Tensor) -> torch.Tensor:
    mean = torch.tensor(IMAGENET_MEAN, dtype=images01.dtype, device=images01.device).view(1, 3, 1, 1)
    std = torch.tensor(IMAGENET_STD, dtype=images01.dtype, device=images01.device).view(1, 3, 1, 1)
    return (images01 - mean) / std


class Stem(nn.Module):
    """Normalise, patch-embed, prepend CLS, add a precomputed position embedding, insert registers."""

    def __init__(self, hub_backbone: nn.Module, input_size: int):
        super().__init__()
        n = grid_side(input_size)
        self.patch_embed = hub_backbone.patch_embed
        self.cls_token = hub_backbone.cls_token
        self.register_tokens = hub_backbone.register_tokens
        with torch.no_grad():
            dummy = torch.zeros(1, n * n + 1, D_MODEL)
            pos = hub_backbone.interpolate_pos_encoding(dummy, input_size, input_size).detach().clone()
        self.register_buffer("pos_embed", pos)
        self.register_buffer("mean", torch.tensor(IMAGENET_MEAN).view(1, 3, 1, 1))
        self.register_buffer("std", torch.tensor(IMAGENET_STD).view(1, 3, 1, 1))

    def forward(self, images01: torch.Tensor) -> torch.Tensor:
        x = self.patch_embed((images01 - self.mean) / self.std)
        x = torch.cat((self.cls_token.expand(x.shape[0], -1, -1), x), dim=1) + self.pos_embed
        registers = self.register_tokens.expand(x.shape[0], -1, -1)
        return torch.cat((x[:, :1], registers, x[:, 1:]), dim=1)


class Backbone(nn.Module):
    """Frozen DINOv2 truncated at a read layer L (output of `blocks[L-1]`, before the final norm)."""

    def __init__(self, classifier: nn.Module, layer: int, input_size: int = 224):
        super().__init__()
        if not 1 <= layer <= N_BLOCKS:
            raise ValueError(f"layer must be in 1..{N_BLOCKS}, got {layer}")
        hub = classifier.backbone
        self.layer = layer
        self.input_size = input_size
        self.stem = Stem(hub, input_size)
        self.blocks = nn.ModuleList(hub.blocks[:layer])

    @property
    def n_patches(self) -> int:
        return grid_side(self.input_size) ** 2

    def forward(self, images01: torch.Tensor) -> torch.Tensor:
        """[B, 3, S, S] in [0, 1] -> residual [B, 5 + N, 384] at the read layer."""
        x = self.stem(images01)
        for block in self.blocks:
            x = block(x)
        return x

    forward_to = forward

    def forward_layers(self, images01: torch.Tensor, layers: tuple[int, ...]) -> list[torch.Tensor]:
        """Residuals at several read layers (each <= self.layer) from one pass, in the order given."""
        wanted = set(layers)
        if max(wanted) > self.layer:
            raise ValueError(f"layers {layers} exceed the truncation at {self.layer}")
        captured = {}
        x = self.stem(images01)
        for index, block in enumerate(self.blocks, start=1):
            x = block(x)
            if index in wanted:
                captured[index] = x
        return [captured[layer] for layer in layers]


class Tail(nn.Module):
    """`blocks[L..11]`, final norm, concat(CLS, mean of patch tokens; registers excluded), linear head."""

    def __init__(self, classifier: nn.Module, layer: int):
        super().__init__()
        hub = classifier.backbone
        self.layer = layer
        self.blocks = nn.ModuleList(hub.blocks[layer:])
        self.norm = hub.norm
        self.head = classifier.linear_head

    def forward(self, residual: torch.Tensor) -> torch.Tensor:
        x = residual
        for block in self.blocks:
            x = block(x)
        x = self.norm(x)
        cls, _, patches = split_tokens(x)
        return self.head(torch.cat([cls, patches.mean(dim=1)], dim=1))


def split_tokens(x: torch.Tensor) -> tuple[torch.Tensor, torch.Tensor, torch.Tensor]:
    """[B, 5 + N, D] -> (CLS [B, D], registers [B, 4, D], patches [B, N, D])."""
    return x[:, 0], x[:, 1:N_PREFIX], x[:, N_PREFIX:]


def join_tokens(prefix: torch.Tensor, patches: torch.Tensor) -> torch.Tensor:
    """Inverse of the split for edits: prefix [B, 5, D] (CLS + registers) and patches [B, N, D]."""
    return torch.cat([prefix, patches], dim=1)
