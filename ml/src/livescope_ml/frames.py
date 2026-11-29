"""Per-image analysis shared by causal, zoom-check and demo-image: residual, exact z and the top-k slots."""
from __future__ import annotations

from collections.abc import Iterator, Sequence
from dataclasses import dataclass
from pathlib import Path

import numpy as np
import pyarrow.parquet as pq
import torch
from torch.utils.data import DataLoader

from livescope_ml.backbone import N_PREFIX, Backbone
from livescope_ml.export.coreml import TopKGraph
from livescope_ml.sae import MatryoshkaBatchTopKSAE
from livescope_ml.stats import AppViewDataset, ExampleImage

DENSE_FREQUENCY = 0.15


@dataclass(frozen=True)
class FeatureTable:
    """Catalog-side per-feature facts the app uses: scale (p99), dense, eligible (non-dead, non-dense)."""

    scale: np.ndarray
    dense: np.ndarray
    eligible: np.ndarray
    groups_of: np.ndarray
    labels: tuple[str, ...] = ()  # catalog labels when known (empty: show "Feature #id")
    shown: np.ndarray | None = None  # catalog labelShown when known

    @classmethod
    def from_catalog(cls, catalog_json: Path, shown_only: bool = False) -> "FeatureTable":
        """From a FeatureCatalog's catalog.json (what the app reads); `shown_only` mirrors the app's default rail."""
        import json

        features = json.loads(catalog_json.read_text())["features"]
        frequency = np.array([f["frequency"] for f in features])
        dense = np.array([f["dense"] for f in features])
        shown = np.array([f["labelShown"] for f in features])
        eligible = (frequency > 0) & ~dense & (shown if shown_only else True)
        return cls(scale=np.array([f["scale"] for f in features], dtype=np.float64), dense=dense, eligible=eligible,
                   groups_of=np.array([f["group"] for f in features]), labels=tuple(f["label"] for f in features),
                   shown=shown)

    def name(self, feature: int, max_label: int = 40) -> str:
        label = self.labels[feature] if self.labels else ""
        if len(label) > max_label:
            label = label[: max_label - 1] + "…"
        return f"{label} (#{feature})" if label else f"Feature #{feature}"

    @classmethod
    def from_stats(cls, stats_dir: Path) -> "FeatureTable":
        table = pq.read_table(stats_dir / "stats.parquet").to_pydict()
        frequency = np.asarray(table["frequency"])
        dense = frequency > DENSE_FREQUENCY
        return cls(scale=np.asarray(table["scale"], dtype=np.float64), dense=dense,
                   eligible=(frequency > 0) & ~dense, groups_of=np.asarray(table["group"]))


@dataclass(frozen=True)
class Frame:
    image_id: str
    view: torch.Tensor  # [3, S, S] in [0, 1]
    residual: torch.Tensor  # [T, d] raw
    z: torch.Tensor  # [N, F] inference sparsity, exact
    slot_ids: np.ndarray  # [N, sum(slots)] global ids
    slot_values: np.ndarray  # [N, sum(slots)]


@torch.no_grad()
def analyse(backbone: Backbone, sae: MatryoshkaBatchTopKSAE, images: Sequence[ExampleImage], device: torch.device,
            batch_size: int = 32, workers: int = 4) -> Iterator[Frame]:
    backbone, sae = backbone.to(device).eval(), sae.to(device).eval()
    topk = TopKGraph(sae.config.group_ranges, sae.config.slots)
    starts = torch.tensor([s for s, _ in sae.config.group_ranges])
    loader = DataLoader(AppViewDataset(images, backbone.input_size), batch_size=batch_size, num_workers=workers)
    for views, index in loader:
        residual = backbone(views.to(device)).float()
        z = sae.encode(sae.normalize(residual[:, N_PREFIX:]))
        *local, values = topk(z)
        ids = torch.cat([ix.long() + s for ix, s in zip(local, starts.to(device))], -1)
        for i in range(views.shape[0]):
            yield Frame(images[int(index[i])].image_id, views[i], residual[i].cpu(), z[i].cpu(),
                        ids[i].cpu().numpy(), values[i].cpu().numpy())
