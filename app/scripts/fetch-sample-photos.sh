#!/usr/bin/env bash
# Copies the 4 Open Images sample photos into app/Artifacts/SamplePhotos/ (gitignored, bundled as SamplePhotos/ by
# both app targets) together with attributions.json, their per-image credits, which About shows. The credits are
# read from the gallery's ATTRIBUTION.md (source of truth, on the ml branch); photos and credits stay out of git.
#
# Usage: scripts/fetch-sample-photos.sh [--remove]
#   LIVESCOPE_SAMPLE_PHOTO_DIR  folder holding <image id>.jpg (default: the ml worktree's ml/.cache/oi-causal)
#   LIVESCOPE_ATTRIBUTION       ATTRIBUTION.md (default: docs/gallery/ATTRIBUTION.md in this checkout, else on work/ml)
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
target="$app_dir/Artifacts/SamplePhotos"
if [[ "${1:-}" == "--remove" ]]; then
  rm -rf "$target"
  echo "removed $target"
  exit 0
fi

ml_worktree="$(dirname "$(git -C "$app_dir" rev-parse --path-format=absolute --git-common-dir)")"
photo_dir="${LIVESCOPE_SAMPLE_PHOTO_DIR:-$(git -C "$app_dir" worktree list --porcelain | sed -n 's/^worktree //p' | grep '/ml$' | head -1)/ml/.cache/oi-causal}"
attribution="$(mktemp)"
trap 'rm -f "$attribution"' EXIT
if [[ -n "${LIVESCOPE_ATTRIBUTION:-}" ]]; then
  cp "$LIVESCOPE_ATTRIBUTION" "$attribution"
elif [[ -f "$app_dir/../docs/gallery/ATTRIBUTION.md" ]]; then
  cp "$app_dir/../docs/gallery/ATTRIBUTION.md" "$attribution"
else
  git -C "$ml_worktree" show work/ml:docs/gallery/ATTRIBUTION.md > "$attribution"
fi

mkdir -p "$target"
python3 - "$attribution" "$photo_dir" "$target" <<'PY'
import json, shutil, sys
from pathlib import Path

attribution, photo_dir, target = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])
# Bundle order is the sample strip order.
order = ["dog", "car", "forks", "snail"]
rows = {}
for line in open(attribution, encoding="utf-8"):
    cells = [c.strip() for c in line.strip().strip("|").split("|")]
    if len(cells) == 6 and cells[0] in order:
        photo, image_id, author, author_url, original_url, licence = cells
        name, _, url = licence.partition(" (")
        rows[photo] = {
            "photo": photo, "imageID": image_id, "author": author, "authorURL": author_url,
            "originalURL": original_url, "license": name, "licenseURL": url.rstrip(")"),
        }
missing = [p for p in order if p not in rows]
if missing:
    sys.exit(f"error: ATTRIBUTION.md has no row for {missing}")
credits = []
for index, photo in enumerate(order, start=1):
    row = rows[photo]
    source = photo_dir / f"{row['imageID']}.jpg"
    if not source.exists():
        sys.exit(f"error: {source} is missing")
    file = f"{index}-{photo}.jpg"
    shutil.copyfile(source, target / file)
    credits.append({"file": file, **row, "changes": "Cropped to a square, resized and shown with LiveScope's feature overlay."})
(target / "attributions.json").write_text(json.dumps(credits, indent=2) + "\n", encoding="utf-8")
print(f"copied {len(credits)} sample photos and attributions.json to {target}")
PY
