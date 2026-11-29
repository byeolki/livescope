#!/bin/sh
# Copies the film's inputs into the project. Footage, photos and the system font stay out of git
# (.gitignore); numbers.json is copied in so the film reads one pinned file.
set -eu
cd "$(dirname "$0")/.."
ML="${LIVESCOPE_ML:-/Users/byeolki/.paseo/worktrees/06kdpd3a/ml}"
mkdir -p public/footage public/shots public/fonts src/data
cp /tmp/livescope-qa/video/* public/footage/ 2>/dev/null || echo "no footage yet in /tmp/livescope-qa/video"
cp /tmp/livescope-shots-v2/*.png public/shots/
cp /System/Library/Fonts/SFNSMono.ttf public/fonts/
cp "$ML/ml/results/numbers.json" src/data/numbers.json
shasum -a 256 src/data/numbers.json
