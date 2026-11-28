"""FeatureCatalog bundle (design 04 section 4): write catalog.json, thumbs.bin, decoder.f16, classes.json,
attributions.json; validate schema, structure, per-tier thumbnail counts and the size ceiling."""
from __future__ import annotations

import io
import json
from dataclasses import dataclass, field
from pathlib import Path

import jsonschema
import numpy as np
from PIL import Image

from livescope_ml.config import CONTRACT_VERSION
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
            # Significant digits, not decimals: a rare feature must never round to 0 (which means dead).
            "frequency": float(f"{f.frequency:.4g}"), "scale": float(f"{f.scale:.4g}"), "dense": f.dense,
            "thumbs": thumbs,
        })
    catalog = {
        "contract": CONTRACT_VERSION, "saeId": header.sae_id, "dSae": header.d_sae, "groups": list(header.groups),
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


INTERIM_TIERS = {"shown": 4, "other": 2}
LADDER = ({"shown": 4, "other": 2, "quality": 60}, {"shown": 3, "other": 2, "quality": 60},
          {"shown": 3, "other": 1, "quality": 60}, {"shown": 3, "other": 1, "quality": 50})


def reencode(jpeg: bytes, quality: int) -> bytes:
    buffer = io.BytesIO()
    Image.open(io.BytesIO(jpeg)).convert("RGB").save(buffer, "JPEG", quality=quality)
    return buffer.getvalue()


def tier_thumbs(available: list[tuple[bytes, int]], count: int) -> list[tuple[bytes, int]]:
    """Exactly `count` thumbnails; a feature with fewer distinct examples repeats them (cycled)."""
    if count == 0 or not available:
        return []
    return [available[i % len(available)] for i in range(count)]


def fit_ladder(features: list[FeatureEntry], available: dict[int, list[tuple[bytes, int]]],
               fixed_bytes: int) -> tuple[dict, list[dict]]:
    """Steps down the fixed ladder until thumbs.bin fits `CATALOG_BUDGET_BYTES - fixed_bytes`.
    Returns the chosen step and the measured bytes per tier of every step tried."""
    ceiling = CATALOG_BUDGET_BYTES - fixed_bytes
    tried = []
    for step in LADDER:
        shown_bytes = other_bytes = 0
        for f in features:
            if f.dead:
                f.thumbs = []
                continue
            count = step["shown"] if f.label_shown else step["other"]
            thumbs = tier_thumbs(available.get(f.id, []), count)
            if step["quality"] != 60:
                thumbs = [(reencode(j, step["quality"]), a) for j, a in thumbs]
            f.thumbs = thumbs
            size = sum(len(j) for j, _ in thumbs)
            if f.label_shown:
                shown_bytes += size
            else:
                other_bytes += size
        tried.append({**step, "shown_bytes": shown_bytes, "other_bytes": other_bytes, "ceiling": ceiling})
        if shown_bytes + other_bytes <= ceiling:
            return step, tried
    return LADDER[-1], tried


NO_OWNER_FIXTURES = "no labelled owner fixtures yet (ADR-040)"


def owner_fixtures(fixtures_dir: Path) -> list[tuple[Path, str]]:
    """(photo, expected class name) pairs from `expected.tsv` (`file<TAB>class name`); empty until committed."""
    tsv = fixtures_dir / "expected.tsv"
    if not tsv.exists():
        return []
    pairs = []
    for line in tsv.read_text(encoding="utf-8").splitlines():
        if line.strip():
            name, expected = line.split("\t")
            pairs.append((fixtures_dir / name, expected.strip()))
    return pairs


def named_top1_failures(set_dir: Path, fixtures: list[tuple[Path, str]]) -> list[str]:
    """Runs encoder + tail (Core ML, contract units) on each fixture; failures name the expected and got class."""
    import coremltools as ct

    from livescope_ml.export.coreml import COMPUTE_UNITS, ENCODER_NAME, TAIL_NAME
    from livescope_ml.preprocess import app_view

    encoder = ct.models.MLModel(str(set_dir / f"{ENCODER_NAME}.mlpackage"), compute_units=COMPUTE_UNITS[ENCODER_NAME])
    tail = ct.models.MLModel(str(set_dir / f"{TAIL_NAME}.mlpackage"), compute_units=COMPUTE_UNITS[TAIL_NAME])
    size = int(encoder.user_defined_metadata["livescope.input_size"])
    classes = display_names()
    failures = []
    for photo, expected in fixtures:
        residual = encoder.predict({"image": app_view(Image.open(photo), size)})["residual"]
        logits = tail.predict({"residual": np.repeat(residual, 3, axis=0)})["logits"][0]
        got = classes[int(np.argmax(logits))]
        if got != expected:
            failures.append(f"{photo.name}: expected {expected!r}, got {got!r}")
    return failures


DENSE_FREQUENCY = 0.15
CATALOG_JSON_ESTIMATE = 2_600_000


def build_interim(set_dir: Path, stats_dir: Path, crops_dir: Path, metrics: dict, attributions_by_id: dict[str, dict],
                  out_dir: Path, labels: dict[int, dict] | None = None) -> dict:
    """Interim catalog (real thumbnails, no labels, `interim: true`) for a trained or stub set; with `labels`
    ({feature: {label, consistency, confidence, shown}}) the labelled catalog (`interim: false`)."""
    import pyarrow.parquet as pq

    from livescope_ml.checkpoint import WEIGHTS, load_sae, sae_id
    from livescope_ml.crops import thumb_path

    sae = load_sae(set_dir)
    cfg = sae.config
    stats = pq.read_table(stats_dir / "stats.parquet").to_pydict()
    examples = pq.read_table(stats_dir / "top_examples.parquet").to_pydict()
    if len(stats["feature"]) != cfg.d_sae:
        raise ValueError("stats.parquet does not cover every feature")

    used: dict[str, int] = {}
    attributions: list[dict] = []
    available: dict[int, list[tuple[bytes, int]]] = {}
    for f, rank, image_id in sorted(zip(examples["feature"], examples["rank"], examples["image_id"])):
        path = thumb_path(crops_dir, f, rank)
        if not path.exists():
            continue
        if image_id not in used:
            used[image_id] = len(attributions)
            attributions.append(attributions_by_id.get(image_id, {"imageId": image_id, "author": "", "authorUrl": "",
                                                                   "originalUrl": "", "license": ""}))
        available.setdefault(int(f), []).append((path.read_bytes(), used[image_id]))

    group_of = np.searchsorted(np.array(cfg.groups), np.arange(cfg.d_sae), side="right")
    features = [FeatureEntry(id=f, group=int(group_of[f]), frequency=float(stats["frequency"][f]),
                             scale=float(stats["scale"][f]), dense=bool(stats["frequency"][f] > DENSE_FREQUENCY))
                for f in range(cfg.d_sae)]
    for f in features:
        entry = (labels or {}).get(f.id)
        if entry and entry.get("label") and not f.dead:
            f.label, f.label_source = entry["label"], "vlm"
            f.confidence, f.consistency = entry.get("confidence"), entry.get("consistency")
            f.label_shown = bool(entry.get("shown"))
    # A feature that fired but has no rendered thumbnail (its images failed to load) cannot meet its tier; it is
    # written as dead so the app never shows it, and the count is reported so it is not silent.
    no_thumbs = [f.id for f in features if f.frequency > 0 and f.id not in available]
    for f in features:
        if f.id in no_thumbs:
            f.frequency = 0.0
    fixed = 2 * cfg.d_sae * cfg.d_in + CATALOG_JSON_ESTIMATE + len(json.dumps(attributions)) + 40_000
    step, tried = fit_ladder(features, available, fixed)
    header = CatalogHeader(
        sae_id=sae_id(set_dir / WEIGHTS), d_sae=cfg.d_sae, groups=cfg.groups, slots=cfg.slots, layer=cfg.layer,
        interim=labels is None, thumb_tiers={"shown": step["shown"], "other": step["other"]},
        metrics={"ev": [round(float(v), 4) for v in metrics["ev"]], "l0": round(float(metrics["l0"]), 3),
                 "dead": round(float(metrics["dead"]), 4)},
    )
    sizes = write_bundle(out_dir, header, features, sae.decoder_raw_space().detach().numpy(), attributions)
    return {"sizes": sizes, "total": sum(sizes.values()), "ladder": tried, "chosen": step,
            "labelled": sum(f.label_source == "vlm" for f in features), "shown": sum(f.label_shown for f in features),
            "features_with_thumbs": sum(bool(f.thumbs) for f in features),
            "fired_without_thumbnail_written_dead": len(no_thumbs)}
