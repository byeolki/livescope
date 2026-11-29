#!/usr/bin/env bash
# R1 on the rental (ADR-044): layers 10 and 11 trained together, then eval, stats, crops, SC9, SC12 per layer.
# Run inside tmux from /workspace/ml after setup and downloads: bash scripts/r1.sh 2>&1 | tee runs/r1.log
set -euo pipefail
COCO=${COCO:-/workspace/data/coco}
OI=${OI:-/workspace/data/oi}
RUNS=${RUNS:-runs/r1}
TOKENS=${TOKENS:-200000000}
LS="uv run --no-sync livescope"
mkdir -p "$RUNS"
stamp() { echo "[$(date -u +%H:%M:%S)] $*"; }

stamp "train layers 10 and 11 ($TOKENS tokens)"
[ -f "$RUNS/L10/sae.safetensors" ] && [ -f "$RUNS/L11/sae.safetensors" ] && stamp "already trained, skipping" || \
$LS train --coco "$COCO" --layers 10 11 --out "$RUNS" --tokens "$TOKENS" --workers "${WORKERS:-40}"

for L in 10 11; do
  R="$RUNS/L$L"
  stamp "layer $L: held-out extraction"
  [ -f "$RUNS/heldout-L$L.npy" ] || $LS extract --coco "$COCO" --layer "$L" --out "$RUNS/heldout-L$L.npy" --workers 16
  [ -f "$RUNS/oi-L$L.npy" ] || $LS extract --images "$OI/images" --subset "$OI/subset.csv" --limit 2000 --layer "$L" --out "$RUNS/oi-L$L.npy" --workers 16
  stamp "layer $L: eval"
  [ -f "$R/metrics.json" ] || $LS eval --run "$R" --held-out "$RUNS/heldout-L$L.npy" --coco "$COCO"
  [ -f "$R/metrics-openimages.json" ] || $LS eval --run "$R" --held-out "$RUNS/oi-L$L.npy" --images "$OI/images" --out "$R/metrics-openimages.json"
  stamp "layer $L: stats and crops"
  [ -f "$R/stats/top_examples.parquet" ] || $LS stats --sae "$R" --subset "$OI/subset.csv" --images "$OI/images" --out "$R/stats" --workers 16
  [ -f "$R/crops/review_sample.json" ] || $LS crops --stats "$R/stats" --subset "$OI/subset.csv" --images "$OI/images" --out "$R/crops" --workers 48
  stamp "layer $L: causal and zoom"
  $LS causal --sae "$R" --stats "$R/stats" --subset "$OI/subset.csv" --images "$OI/images" --out "$R/causal.json"
  $LS zoom-check --sae "$R" --stats "$R/stats" --subset "$OI/subset.csv" --images "$OI/images" --metrics "$R/metrics.json" --out "$R/zoom.json"
done
stamp "R1 done"
