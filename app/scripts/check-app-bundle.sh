#!/usr/bin/env bash
# Post-build check: every built LiveScope .app contains the three compiled models.
#
# Usage: scripts/check-app-bundle.sh <App.app> [<App.app> ...]
#        scripts/check-app-bundle.sh --derived-data <path>   (checks every LiveScope*.app under Build/Products)
set -euo pipefail

models=(LiveScopeEncoder LiveScopeTopK LiveScopeTail)
apps=()
if [[ "${1:-}" == "--derived-data" ]]; then
  while IFS= read -r app; do apps+=("$app"); done < <(find "$2/Build/Products" -maxdepth 2 -name 'LiveScope*.app' -type d)
else
  apps=("$@")
fi
if (( ${#apps[@]} == 0 )); then
  echo "error: no .app given or found" >&2
  exit 2
fi

status=0
for app in "${apps[@]}"; do
  resources="$app"
  [[ -d "$app/Contents/Resources" ]] && resources="$app/Contents/Resources"
  for model in "${models[@]}"; do
    if [[ ! -d "$resources/$model.mlmodelc" ]]; then
      echo "FAIL $app: missing $model.mlmodelc" >&2
      status=1
    fi
  done
  if [[ ! -f "$resources/FeatureCatalog/catalog.json" ]]; then
    echo "FAIL $app: missing FeatureCatalog/catalog.json" >&2
    status=1
  fi
  (( status == 0 )) && echo "ok   $app: ${models[*]/%/.mlmodelc} + FeatureCatalog"
done
exit $status
