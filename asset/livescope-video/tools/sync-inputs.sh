#!/bin/sh
# Copies the film's inputs into the project. Footage, photos and the system font stay out of git
# (.gitignore); numbers.json is copied in so the film reads one pinned file.
set -eu
cd "$(dirname "$0")/.."
ML="${LIVESCOPE_ML:-/Users/byeolki/.paseo/worktrees/06kdpd3a/ml}"
mkdir -p public/footage public/shots public/fonts src/data
# Simulator recordings are variable frame rate; a constant 30 fps copy seeks exactly.
for f in /tmp/livescope-qa/video/*.mp4; do
  ffmpeg -v error -y -i "$f" -vf fps=30 -c:v libx264 -preset medium -crf 14 -pix_fmt yuv420p -an "public/footage/$(basename "$f")"
done
cp /tmp/livescope-shots-v2/*.png public/shots/
cp /System/Library/Fonts/SFNSMono.ttf public/fonts/
cp "$ML/ml/results/numbers.json" src/data/numbers.json
cp /tmp/livescope-qa/video/3AblationFrozen.json src/data/ablation-take.json
shasum -a 256 src/data/numbers.json
./tools/extract-stills.sh
