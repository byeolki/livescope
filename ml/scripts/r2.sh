#!/usr/bin/env bash
# R2 on the rental (ADR-044): full Open Images validation stats and crops, VLM labels and held-out scores for
# the given layers. Usage (in tmux): bash scripts/r2.sh 10 11 2>&1 | tee runs/r2.log
set -euo pipefail
OI=${OI:-/workspace/data/oi}
RUNS=${RUNS:-runs/r1}
VLLM_PY=${VLLM_PY:-/workspace/vllm-env/bin/python}
MODEL=${MODEL:-/workspace/models/Qwen3-VL-8B-Instruct}
LS="uv run --no-sync livescope"
stamp() { echo "[$(date -u +%H:%M:%S)] $*"; }

for L in "$@"; do
  R="$RUNS/L$L"
  stamp "layer $L: full-validation stats and crops"
  $LS stats --sae "$R" --subset "$OI/full.csv" --images "$OI/images" --out "$R/stats-full" --workers 40
  $LS crops --stats "$R/stats-full" --subset "$OI/full.csv" --images "$OI/images" --out "$R/crops-full" --workers 48
  stamp "layer $L: labels"
  $LS label --sae "$R" --stats "$R/stats-full" --subset "$OI/full.csv" --images "$OI/images" --out "$R/labels" --vllm-python "$VLLM_PY" --model "$MODEL" --workers 48
  stamp "layer $L: scores"
  $LS score --sae "$R" --stats "$R/stats-full" --subset "$OI/full.csv" --images "$OI/images" --out "$R/labels" --vllm-python "$VLLM_PY" --model "$MODEL" --workers 48
done
stamp "R2 done"
