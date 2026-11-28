"""Held-out eval activations: all patches of the held-out images (app view), one fp16 .npy."""
from __future__ import annotations

from pathlib import Path

import numpy as np
import torch
from torch.utils.data import DataLoader

from livescope_ml.backbone import N_PREFIX, Backbone
from livescope_ml.data.loader import EvalDataset


@torch.no_grad()
def extract_patch_tokens(backbone: Backbone, paths: list[Path], device: torch.device, batch_size: int = 64,
                         workers: int = 8) -> np.ndarray:
    """[len(paths) * N, d] float16, images in `paths` order, patches row-major within each image."""
    backbone = backbone.to(device).eval()
    loader = DataLoader(EvalDataset(paths, backbone.input_size), batch_size=batch_size, num_workers=workers)
    chunks = []
    for views, _ in loader:
        with torch.autocast(device.type, dtype=torch.bfloat16, enabled=device.type == "cuda"):
            residual = backbone(views.to(device))
        chunks.append(residual[:, N_PREFIX:].float().reshape(-1, residual.shape[-1]).cpu().numpy().astype(np.float16))
    return np.concatenate(chunks)


def write_eval_set(backbone: Backbone, paths: list[Path], out: Path, device: torch.device, workers: int = 8) -> Path:
    out.parent.mkdir(parents=True, exist_ok=True)
    np.save(out, extract_patch_tokens(backbone, paths, device, workers=workers))
    return out
