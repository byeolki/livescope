#!/usr/bin/env bash
# Marker relabel pass for layers already through scripts/r2.sh: re-ask features whose label describes the red
# location box, then rescore only those. Usage: bash scripts/r2-relabel.sh 11 2>&1 | tee runs/r2-relabel.log
set -euo pipefail
OI=${OI:-/workspace/data/oi}
RUNS=${RUNS:-runs/r1}
VLLM_PY=${VLLM_PY:-/workspace/vllm-env/bin/python}
MODEL=${MODEL:-/workspace/models/Qwen3-VL-8B-Instruct}
LS="uv run --no-sync livescope"
stamp() { echo "[$(date -u +%H:%M:%S)] $*"; }

for L in "$@"; do
  R="$RUNS/L$L"
  stamp "layer $L: marker relabel"
  $LS label --relabel-markers --sae "$R" --stats "$R/stats-full" --subset "$OI/full.csv" --images "$OI/images" --out "$R/labels" --vllm-python "$VLLM_PY" --model "$MODEL"
  stamp "layer $L: rescore relabelled"
  $LS score --relabel-markers --sae "$R" --stats "$R/stats-full" --subset "$OI/full.csv" --images "$OI/images" --out "$R/labels" --vllm-python "$VLLM_PY" --model "$MODEL" --workers 48
done
stamp "relabel done"
