"""`docs/gallery/` (w3-ml T4): per photo the app's Map overlay at Coarse, Mid and Fine with the rail features and the
causal table (original, ablated, matched control), plus optional chosen ablations, `index.md` and `ATTRIBUTION.md`."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

GALLERY_JPEG_QUALITY = 85
NO_WARRANTY = ("Google states for Open Images: \"we make no representations or warranties regarding the license status "
               "of each image and you should verify the license for each image yourself.\"")


@dataclass(frozen=True)
class GalleryPhoto:
    name: str  # short slug used in file names, e.g. "dog"
    path: Path
    ablate: int | None = None  # extra Fine render ablating this feature


def attribution_markdown(entries: list[tuple[str, dict]]) -> str:
    lines = ["# Gallery photo credits", "",
             "Every photo in this gallery comes from the Open Images V7 validation set",
             "(https://storage.googleapis.com/openimages/web/index.html) and is licensed under Creative Commons",
             "Attribution 2.0 (https://creativecommons.org/licenses/by/2.0/) by the author listed below.", "",
             "**Changes:** each photo was centre-cropped to a square, resized, overlaid with LiveScope's feature Map",
             "(coloured patches), and placed next to text panels (feature names and classifier readouts); the results",
             "were saved as JPEG.", "", NO_WARRANTY, "",
             "| Photo | Image ID | Author | Author URL | Original URL | Licence |", "|-|-|-|-|-|-|"]
    for name, record in entries:
        lines.append(f"| {name} | {record['imageId']} | {record['author'].replace('|', '/')} | {record['authorUrl']} | "
                     f"{record['originalUrl']} | CC BY 2.0 ({record['license']}) |")
    return "\n".join(lines) + "\n"


def index_markdown(rows: list[dict], sae_id: str, layer: int) -> str:
    lines = ["# LiveScope gallery", "",
             f"What the app shows for four Open Images photos, rendered offline from the release set `{sae_id}`",
             f"(layer {layer}) with `livescope gallery`. Each image: the photo with the Map overlay (each patch tinted",
             "with the strongest of the 5 rail features), the rail (labelled features; reserved newest-level slots are",
             "marked), and the classifier's readout: original, without the ablated feature, and without a matched",
             "control (same activation mass and spread). Photo credits: [ATTRIBUTION.md](ATTRIBUTION.md).", ""]
    for row in rows:
        lines += [f"## {row['name']}", "", row["summary"], ""]
        for level, file in row["files"]:
            lines += [f"**{level}**", "", f"![{row['name']} {level}]({file})", ""]
    return "\n".join(lines)
