"""Image decode and augmentation views with per-item deterministic seeding (independent of worker count)."""
from __future__ import annotations

import math
from collections.abc import Sequence
from pathlib import Path

import torch
import torchvision.transforms.v2.functional as TF
from PIL import Image
from torch.utils.data import DataLoader, Dataset

from livescope_ml.preprocess import app_view, to_tensor01
from livescope_ml.seeding import derive_seed

CROP_SCALE = (0.35, 1.0)
CROP_RATIO = (3 / 4, 4 / 3)
FLIP_P = 0.5


def random_resized_crop_box(width: int, height: int, gen: torch.Generator) -> tuple[int, int, int, int]:
    """(top, left, h, w) sampled like torchvision's RandomResizedCrop, but from an explicit generator."""
    area = width * height
    log_lo, log_hi = math.log(CROP_RATIO[0]), math.log(CROP_RATIO[1])
    for _ in range(10):
        target = area * (CROP_SCALE[0] + (CROP_SCALE[1] - CROP_SCALE[0]) * torch.rand(1, generator=gen).item())
        ratio = math.exp(log_lo + (log_hi - log_lo) * torch.rand(1, generator=gen).item())
        w = round(math.sqrt(target * ratio))
        h = round(math.sqrt(target / ratio))
        if 0 < w <= width and 0 < h <= height:
            top = int(torch.randint(0, height - h + 1, (1,), generator=gen))
            left = int(torch.randint(0, width - w + 1, (1,), generator=gen))
            return top, left, h, w
    side = min(width, height)
    return (height - side) // 2, (width - side) // 2, side, side


def augmented_view(image: Image.Image, size: int, gen: torch.Generator) -> torch.Tensor:
    top, left, h, w = random_resized_crop_box(*image.size, gen)
    view = TF.resized_crop(to_tensor01(image), top, left, h, w, [size, size], antialias=True)
    if torch.rand(1, generator=gen).item() < FLIP_P:
        view = TF.horizontal_flip(view)
    return view.clamp(0, 1)


class ViewDataset(Dataset):
    """Item i of epoch e: one augmented view plus the patch indices to keep, both seeded by (seed, e, i)."""

    def __init__(self, paths: Sequence[Path], size: int, patches_per_view: int, n_patches: int, seed: int, epoch: int):
        self.paths, self.size, self.keep, self.n_patches = list(paths), size, patches_per_view, n_patches
        self.seed, self.epoch = seed, epoch

    def __len__(self) -> int:
        return len(self.paths)

    def __getitem__(self, index: int):
        gen = torch.Generator().manual_seed(derive_seed("view", self.seed, self.epoch, index))
        with Image.open(self.paths[index]) as image:
            view = augmented_view(image.convert("RGB"), self.size, gen)
        patches = torch.randperm(self.n_patches, generator=gen)[: self.keep]
        return view, patches, index


class EvalDataset(Dataset):
    """App-style view (centre square, resize), all patches; for held-out metrics and extraction."""

    def __init__(self, paths: Sequence[Path], size: int):
        self.paths, self.size = list(paths), size

    def __len__(self) -> int:
        return len(self.paths)

    def __getitem__(self, index: int):
        with Image.open(self.paths[index]) as image:
            return to_tensor01(app_view(image, self.size)), index


def epoch_order(n: int, seed: int, epoch: int) -> list[int]:
    return torch.randperm(n, generator=torch.Generator().manual_seed(derive_seed("order", seed, epoch))).tolist()


def view_loader(dataset: ViewDataset, batch_size: int, workers: int) -> DataLoader:
    return DataLoader(dataset, batch_size=batch_size, sampler=epoch_order(len(dataset), dataset.seed, dataset.epoch),
                      num_workers=workers, pin_memory=torch.cuda.is_available(), persistent_workers=False,
                      prefetch_factor=4 if workers else None)
