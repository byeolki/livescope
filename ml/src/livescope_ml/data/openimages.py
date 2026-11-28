"""Open Images V7 validation listing (design 03 section 2): CC BY 2.0 filter, per-image attribution, seeded
5,500-image R1 subset (5,000 stats + 500 causal), and a plain HTTPS downloader for the chosen images."""
from __future__ import annotations

import csv
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
from pathlib import Path

from PIL import Image

from livescope_ml.seeding import derive_seed

CC_BY_2 = "https://creativecommons.org/licenses/by/2.0/"
# [verify on the rental] image-info CSV and public bucket layout, from
# https://storage.googleapis.com/openimages/web/download_v7.html
IMAGE_INFO_CSV_URL = "https://storage.googleapis.com/openimages/2018_04/validation/validation-images-with-rotation.csv"
IMAGE_URL = "https://open-images-dataset.s3.amazonaws.com/validation/{image_id}.jpg"
STATS_COUNT = 5000
CAUSAL_COUNT = 500


@dataclass(frozen=True)
class ImageRecord:
    image_id: str
    author: str
    author_url: str
    original_url: str
    license: str
    rotation: float = 0.0

    def attribution(self) -> dict[str, str]:
        return {"imageId": self.image_id, "author": self.author, "authorUrl": self.author_url,
                "originalUrl": self.original_url, "license": self.license}


def is_cc_by_2(license_url: str) -> bool:
    """CC BY 2.0 only; tolerant of http/https and a trailing slash [verify the CSV's exact string on real data]."""
    normalised = license_url.strip().replace("http://", "https://").rstrip("/") + "/"
    return normalised == CC_BY_2


def read_image_info(csv_path: Path) -> list[ImageRecord]:
    """All rows of the image-info CSV whose License is CC BY 2.0; others are skipped."""
    records = []
    with csv_path.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            if not is_cc_by_2(row.get("License", "")):
                continue
            rotation = row.get("Rotation", "") or "0"
            records.append(ImageRecord(
                image_id=row["ImageID"], author=row.get("Author", ""), author_url=row.get("AuthorProfileURL", ""),
                original_url=row.get("OriginalURL", ""), license=CC_BY_2,
                rotation=float(rotation) if rotation.strip() not in ("", "nan") else 0.0,
            ))
    return records


@dataclass(frozen=True)
class Subset:
    stats: list[ImageRecord]
    causal: list[ImageRecord]


def seeded_subset(records: list[ImageRecord], seed: int = 0, stats_count: int = STATS_COUNT,
                  causal_count: int = CAUSAL_COUNT) -> Subset:
    """The first stats_count + causal_count records by seeded hash of the image id; causal never overlaps stats."""
    ranked = sorted(records, key=lambda r: derive_seed("openimages-subset", seed, r.image_id))
    if len(ranked) < stats_count + causal_count:
        raise ValueError(f"only {len(ranked)} CC BY 2.0 images, need {stats_count + causal_count}")
    return Subset(stats=ranked[:stats_count], causal=ranked[stats_count:stats_count + causal_count])


def write_subset_csv(subset: Subset, path: Path) -> None:
    fields = ["split", "ImageID", "Author", "AuthorProfileURL", "OriginalURL", "License", "Rotation"]
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(fields)
        for split, records in (("stats", subset.stats), ("causal", subset.causal)):
            for r in records:
                writer.writerow([split, r.image_id, r.author, r.author_url, r.original_url, r.license, r.rotation])


def read_subset_csv(path: Path) -> Subset:
    stats, causal = [], []
    with path.open(newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            record = ImageRecord(row["ImageID"], row["Author"], row["AuthorProfileURL"], row["OriginalURL"],
                                 row["License"], float(row["Rotation"]))
            (stats if row["split"] == "stats" else causal).append(record)
    return Subset(stats=stats, causal=causal)


def image_path(images_dir: Path, image_id: str) -> Path:
    return images_dir / f"{image_id}.jpg"


def open_upright(path: Path, rotation: float) -> Image.Image:
    """Decode and rotate by the CSV's Rotation (degrees) so the image is upright [verify the sign on real data]."""
    image = Image.open(path).convert("RGB")
    return image.rotate(rotation, expand=True) if rotation else image


def download(records: list[ImageRecord], images_dir: Path, workers: int = 32, timeout: float = 30.0) -> list[str]:
    """Fetches missing images over HTTPS; returns the ids that failed (they are then skipped downstream)."""
    images_dir.mkdir(parents=True, exist_ok=True)

    def fetch(record: ImageRecord) -> str | None:
        target = image_path(images_dir, record.image_id)
        if target.exists() and target.stat().st_size > 0:
            return None
        try:
            with urllib.request.urlopen(IMAGE_URL.format(image_id=record.image_id), timeout=timeout) as response:
                data = response.read()
        except OSError as error:
            return f"{record.image_id}: {error}"
        tmp = target.with_suffix(".part")
        tmp.write_bytes(data)
        tmp.rename(target)
        return None

    with ThreadPoolExecutor(workers) as pool:
        return [failure for failure in pool.map(fetch, records) if failure]
