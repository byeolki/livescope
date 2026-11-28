"""Pinned ImageNet-1k class mapping (ADR-041): index i names DINOv2 linear-head logit i, sorted-WNID order."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

SOURCE_URL = "https://storage.googleapis.com/download.tensorflow.org/data/imagenet_class_index.json"
SOURCE_SHA256 = "a1e7a966a1f601d39e4b43e119b3e7dd4a2ad3ea08cf69847cbaf021013767bc"
TSV_PATH = Path(__file__).with_name("imagenet_synsets.tsv")
N_CLASSES = 1000


def tsv_from_class_index(class_index_json: Path) -> str:
    """One-off generator: `wnid<TAB>lemma` per line from the pinned TensorFlow class index file."""
    raw = class_index_json.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    if digest != SOURCE_SHA256:
        raise ValueError(f"class index SHA-256 {digest} does not match the pinned {SOURCE_SHA256}")
    entries = json.loads(raw)
    rows = [entries[str(i)] for i in range(N_CLASSES)]
    wnids = [wnid for wnid, _ in rows]
    if wnids != sorted(wnids):
        raise ValueError("class index is not in sorted-WNID order")
    return "".join(f"{wnid}\t{lemma}\n" for wnid, lemma in rows)


def load_synsets(path: Path = TSV_PATH) -> list[tuple[str, str]]:
    rows = [tuple(line.split("\t")) for line in path.read_text().splitlines()]
    if len(rows) != N_CLASSES or any(len(r) != 2 for r in rows):
        raise ValueError(f"{path} must hold {N_CLASSES} lines of wnid<TAB>lemma")
    return rows  # type: ignore[return-value]


def display_names(path: Path = TSV_PATH) -> list[str]:
    """`classes.json` content: lemmas with underscores replaced by spaces."""
    return [lemma.replace("_", " ") for _, lemma in load_synsets(path)]
