"""COCO 2017 image listing for SAE training activations: train2017 + unlabeled2017, held-out split by seeded hash."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

from livescope_ml.seeding import derive_seed

SPLITS = ("train2017", "unlabeled2017")
HELD_OUT_SPLIT = "train2017"
HELD_OUT_COUNT = 2000


@dataclass(frozen=True)
class CocoListing:
    train: list[Path]
    held_out: list[Path]


def list_split(root: Path, split: str) -> list[Path]:
    return sorted((root / split).glob("*.jpg"))


def list_coco(root: Path, seed: int = 0, held_out_count: int = HELD_OUT_COUNT) -> CocoListing:
    """Held-out images are the `held_out_count` train2017 files with the smallest seeded hash of their name."""
    held_out_pool = list_split(root, HELD_OUT_SPLIT)
    if not held_out_pool:
        raise FileNotFoundError(f"no {HELD_OUT_SPLIT}/*.jpg under {root}")
    ranked = sorted(held_out_pool, key=lambda p: derive_seed("coco-held-out", seed, p.name))
    held_out = sorted(ranked[:held_out_count])
    held_out_set = set(held_out)
    train = [p for split in SPLITS for p in list_split(root, split) if p not in held_out_set]
    return CocoListing(train=train, held_out=held_out)
