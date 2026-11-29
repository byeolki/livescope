"""Feature statistics and top examples over an example image set (design 03 section 7), app preprocessing."""
from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import pyarrow as pa
import pyarrow.parquet as pq
import torch
from PIL import Image
from torch.utils.data import DataLoader, Dataset

from livescope_ml.backbone import N_PREFIX, Backbone
from livescope_ml.preprocess import app_view, to_tensor01
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.seeding import derive_seed

TOP_EXAMPLES = 48
RESERVOIR = 4096
SCALE_PERCENTILE = 99.0


@dataclass(frozen=True)
class ExampleImage:
    image_id: str
    open: Callable[[], Image.Image]  # returns the upright original-resolution RGB image


class AppViewDataset(Dataset):
    def __init__(self, images: Sequence[ExampleImage], size: int):
        self.images, self.size = list(images), size

    def __len__(self) -> int:
        return len(self.images)

    def __getitem__(self, index: int):
        return to_tensor01(app_view(self.images[index].open(), self.size)), index


IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png"}


def open_exif_upright(path: Path) -> Image.Image:
    from PIL import ImageOps

    return ImageOps.exif_transpose(Image.open(path)).convert("RGB")


def folder_images(folder: Path) -> list[ExampleImage]:
    """Every .jpg/.jpeg/.png in a folder, upright per EXIF orientation (phone photos). Openers are picklable
    (functools.partial of module functions) so DataLoader workers work under spawn as well as fork."""
    from functools import partial

    paths = sorted(p for p in folder.iterdir() if p.suffix.lower() in IMAGE_SUFFIXES)
    return [ExampleImage(p.stem, partial(open_exif_upright, p)) for p in paths]


class StatsAccumulator:
    """Per-feature counts, moments, max, a reservoir of activations for the p99 `scale`, and the top
    examples as (value, image, patch) with at most one patch per image (that image's strongest patch)."""

    def __init__(self, d_sae: int, seed: int = 0, top: int = TOP_EXAMPLES, reservoir: int = RESERVOIR):
        self.d_sae, self.top, self.reservoir_size = d_sae, top, reservoir
        self.active_patches = torch.zeros(d_sae, dtype=torch.long)
        self.image_count = torch.zeros(d_sae, dtype=torch.long)
        self.sum = torch.zeros(d_sae, dtype=torch.float64)
        self.sum_sq = torch.zeros(d_sae, dtype=torch.float64)
        self.max = torch.zeros(d_sae)
        self.seen = torch.zeros(d_sae, dtype=torch.long)
        self.reservoir = torch.full((d_sae, reservoir), float("nan"))
        self.top_value = torch.zeros(d_sae, top)
        self.top_image = torch.full((d_sae, top), -1, dtype=torch.long)
        self.top_patch = torch.full((d_sae, top), -1, dtype=torch.long)
        self.images = 0
        self.patches = 0
        self.gen = torch.Generator().manual_seed(derive_seed("stats-reservoir", seed))

    def add(self, z: torch.Tensor, image_index: torch.Tensor) -> None:
        """z [B, N, F] (cpu, float32); image_index [B] global image indices."""
        b, n, _ = z.shape
        active = z > 0
        self.active_patches += active.sum((0, 1))
        per_image_max, per_image_patch = z.max(dim=1)
        self.image_count += (per_image_max > 0).sum(0)
        self.sum += z.sum((0, 1)).double()
        self.sum_sq += z.pow(2).sum((0, 1)).double()
        self.max = torch.maximum(self.max, per_image_max.max(0).values)
        self.images += b
        self.patches += b * n
        self._merge_top(per_image_max, per_image_patch, image_index)
        self._reservoir_add(z[active], active.nonzero()[:, 2])

    def _merge_top(self, values: torch.Tensor, patches: torch.Tensor, image_index: torch.Tensor) -> None:
        cand_v = torch.cat([self.top_value, values.t()], dim=1)
        cand_i = torch.cat([self.top_image, image_index.unsqueeze(0).expand(self.d_sae, -1)], dim=1)
        cand_p = torch.cat([self.top_patch, patches.t()], dim=1)
        keep_v, order = cand_v.topk(self.top, dim=1)
        self.top_value = keep_v
        self.top_image = cand_i.gather(1, order).masked_fill(keep_v <= 0, -1)
        self.top_patch = cand_p.gather(1, order).masked_fill(keep_v <= 0, -1)

    def _reservoir_add(self, values: torch.Tensor, features: torch.Tensor) -> None:
        """Vectorised Algorithm R per feature (a slot hit twice within one batch keeps the last write)."""
        if values.numel() == 0:
            return
        order = torch.argsort(features, stable=True)
        features, values = features[order], values[order]
        counts = torch.bincount(features, minlength=self.d_sae)
        starts = torch.cumsum(counts, 0) - counts
        rank = torch.arange(features.numel()) - starts[features]
        position = self.seen[features] + rank
        random_slot = (torch.rand(features.numel(), generator=self.gen) * (position + 1).float()).long()
        slot = torch.where(position < self.reservoir_size, position, random_slot)
        keep = slot < self.reservoir_size
        self.reservoir[features[keep], slot[keep]] = values[keep]
        self.seen += counts

    def scale(self) -> np.ndarray:
        q = torch.nanquantile(self.reservoir, SCALE_PERCENTILE / 100, dim=1)
        return torch.nan_to_num(q, nan=0.0).numpy()


@torch.no_grad()
def compute_stats(backbone: Backbone, sae: MatryoshkaBatchTopKSAE, images: Sequence[ExampleImage],
                  device: torch.device, batch_size: int = 64, workers: int = 8, seed: int = 0) -> StatsAccumulator:
    backbone, sae = backbone.to(device).eval(), sae.to(device).eval()
    acc = StatsAccumulator(sae.config.d_sae, seed=seed)
    loader = DataLoader(AppViewDataset(images, backbone.input_size), batch_size=batch_size, num_workers=workers)
    for views, index in loader:
        with torch.autocast(device.type, dtype=torch.bfloat16, enabled=device.type == "cuda"):
            residual = backbone(views.to(device))
        z = sae.encode(sae.normalize(residual[:, N_PREFIX:].float()))
        acc.add(z.float().cpu(), index)
    return acc


def write_stats(acc: StatsAccumulator, images: Sequence[ExampleImage], groups: tuple[int, ...], out_dir: Path,
                sae_id: str, input_size: int = 224) -> tuple[Path, Path]:
    out_dir.mkdir(parents=True, exist_ok=True)
    features = np.arange(acc.d_sae)
    group = np.searchsorted(np.array(groups), features, side="right")
    meta = {b"total_images": str(acc.images).encode(), b"total_patches": str(acc.patches).encode(),
            b"sae_id": sae_id.encode(), b"input_size": str(input_size).encode()}
    stats = pa.table({
        "feature": features, "group": group, "active_patches": acc.active_patches.numpy(),
        "images": acc.image_count.numpy(), "sum": acc.sum.numpy(), "sum_sq": acc.sum_sq.numpy(),
        "max": acc.max.numpy(), "scale": acc.scale(),
        "frequency": acc.active_patches.numpy() / max(acc.patches, 1),
    }).replace_schema_metadata(meta)
    ids = np.array([img.image_id for img in images], dtype=object)
    valid = acc.top_image >= 0
    f_idx, rank = valid.nonzero(as_tuple=True)
    examples = pa.table({
        "feature": f_idx.numpy(), "rank": rank.numpy(), "value": acc.top_value[valid].numpy(),
        "image_id": ids[acc.top_image[valid].numpy()], "patch": acc.top_patch[valid].numpy(),
    }).replace_schema_metadata(meta)
    stats_path, examples_path = out_dir / "stats.parquet", out_dir / "top_examples.parquet"
    pq.write_table(stats, stats_path)
    pq.write_table(examples, examples_path)
    return stats_path, examples_path
