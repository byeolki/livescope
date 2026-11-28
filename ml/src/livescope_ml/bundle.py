"""FeatureCatalog bundle (design 04 section 4): write catalog.json, thumbs.bin, decoder.f16, classes.json,
attributions.json; validate schema, structure, per-tier thumbnail counts and the size ceiling."""
from __future__ import annotations

import json
from dataclasses import dataclass, field
from pathlib import Path

import jsonschema
import numpy as np

from livescope_ml.data.synsets import display_names

SCHEMA_PATH = Path(__file__).parent / "schema" / "catalog.v1.json"
CATALOG_BUDGET_BYTES = 50 * 1024 * 1024
JPEG_SOI = b"\xff\xd8"
FILES = ("catalog.json", "thumbs.bin", "decoder.f16", "classes.json", "attributions.json")


@dataclass
class FeatureEntry:
    id: int
    group: int
    frequency: float
    scale: float
    dense: bool
    label: str = ""
    label_source: str = "none"
    label_shown: bool = False
    confidence: float | None = None
    consistency: int | None = None
    thumbs: list[tuple[bytes, int]] = field(default_factory=list)  # (JPEG bytes, attribution index)

    @property
    def dead(self) -> bool:
        return self.frequency == 0


@dataclass(frozen=True)
class CatalogHeader:
    sae_id: str
    d_sae: int
    groups: tuple[int, ...]
    slots: tuple[int, ...]
    layer: int
    interim: bool
    thumb_tiers: dict[str, int]
    metrics: dict


def expected_thumb_count(feature: dict, tiers: dict[str, int]) -> int:
    if feature["frequency"] == 0:
        return 0
    return tiers["shown"] if feature["labelShown"] else tiers["other"]


def write_bundle(out_dir: Path, header: CatalogHeader, features: list[FeatureEntry], decoder_raw: np.ndarray,
                 attributions: list[dict]) -> dict[str, int]:
    """Writes the five catalog files and returns their sizes in bytes."""
    out_dir.mkdir(parents=True, exist_ok=True)
    blobs = bytearray()
    entries = []
    for f in sorted(features, key=lambda e: e.id):
        thumbs = []
        for jpeg, attribution in f.thumbs:
            thumbs.append([len(blobs), len(jpeg), attribution])
            blobs += jpeg
        entries.append({
            "id": f.id, "group": f.group, "label": f.label, "labelSource": f.label_source,
            "labelShown": f.label_shown, "confidence": f.confidence, "consistency": f.consistency,
            "frequency": round(float(f.frequency), 6), "scale": round(float(f.scale), 4), "dense": f.dense,
            "thumbs": thumbs,
        })
    catalog = {
        "contract": 1, "saeId": header.sae_id, "dSae": header.d_sae, "groups": list(header.groups),
        "slots": list(header.slots), "layer": header.layer, "interim": header.interim,
        "thumbTiers": header.thumb_tiers, "metrics": header.metrics, "features": entries,
    }
    (out_dir / "catalog.json").write_text(json.dumps(catalog, separators=(",", ":")))
    (out_dir / "thumbs.bin").write_bytes(bytes(blobs))
    decoder = np.ascontiguousarray(decoder_raw, dtype="<f2")
    if decoder.shape != (header.d_sae, decoder.shape[1]):
        raise ValueError(f"decoder must be [{header.d_sae}, d_in], got {decoder.shape}")
    (out_dir / "decoder.f16").write_bytes(decoder.tobytes())
    (out_dir / "classes.json").write_text(json.dumps(display_names()))
    (out_dir / "attributions.json").write_text(json.dumps(attributions, separators=(",", ":")))
    return {name: (out_dir / name).stat().st_size for name in FILES}


def validate_bundle(bundle_dir: Path) -> list[str]:
    """All contract violations found in a catalog folder (empty list = valid). Owner-photo checks live elsewhere."""
    errors: list[str] = []
    missing = [n for n in FILES if not (bundle_dir / n).exists()]
    if missing:
        return [f"missing files: {missing}"]
    catalog = json.loads((bundle_dir / "catalog.json").read_text())
    try:
        jsonschema.validate(catalog, json.loads(SCHEMA_PATH.read_text()))
    except jsonschema.ValidationError as e:
        return [f"schema: {e.message} at {list(e.absolute_path)}"]

    d_sae, groups, tiers = catalog["dSae"], catalog["groups"], catalog["thumbTiers"]
    features = catalog["features"]
    if [f["id"] for f in features] != list(range(d_sae)):
        errors.append("features must have exactly dSae entries in id order")
    if groups[-1] != d_sae or len(catalog["slots"]) != len(groups):
        errors.append("groups must end at dSae with one slot count per group")
    starts = [0, *groups[:-1]]
    thumbs = (bundle_dir / "thumbs.bin").read_bytes()
    n_attributions = len(json.loads((bundle_dir / "attributions.json").read_text()))
    for f in features:
        expected_group = next(g for g, (s, e) in enumerate(zip(starts, groups)) if s <= f["id"] < e)
        if f["group"] != expected_group:
            errors.append(f"feature {f['id']}: group {f['group']} != {expected_group}")
        want = expected_thumb_count(f, tiers)
        if len(f["thumbs"]) != want:
            errors.append(f"feature {f['id']}: {len(f['thumbs'])} thumbnails, tier wants {want}")
        for offset, length, attribution in f["thumbs"]:
            if offset + length > len(thumbs) or thumbs[offset:offset + 2] != JPEG_SOI:
                errors.append(f"feature {f['id']}: thumbnail at {offset} is not a JPEG inside thumbs.bin")
            if attribution >= n_attributions:
                errors.append(f"feature {f['id']}: attribution index {attribution} out of range")
        if f["labelSource"] == "none" and f["labelShown"]:
            errors.append(f"feature {f['id']}: labelShown without a label source")
    if catalog["interim"] and any(f["labelSource"] != "none" for f in features):
        errors.append("interim catalog must have labelSource none everywhere")

    decoder_bytes = (bundle_dir / "decoder.f16").stat().st_size
    if decoder_bytes % (2 * d_sae):
        errors.append("decoder.f16 is not [dSae, d_in] float16")
    classes = json.loads((bundle_dir / "classes.json").read_text())
    if classes != display_names():
        errors.append("classes.json differs from the pinned synset mapping")
    total = sum((bundle_dir / n).stat().st_size for n in FILES)
    if total > CATALOG_BUDGET_BYTES:
        errors.append(f"catalog is {total} bytes, over the {CATALOG_BUDGET_BYTES} budget")
    return errors
