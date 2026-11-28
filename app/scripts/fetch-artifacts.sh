#!/usr/bin/env bash
# Copies a built artifact set (three .mlpackage, FeatureCatalog/, fixtures/) into app/Artifacts/ and regenerates
# the Xcode project so the models land in both app targets' Sources phase (Xcode compiles them to .mlmodelc).
#
# Usage: scripts/fetch-artifacts.sh [--stub | --stub-196 | <path-to-artifact-set>]
# Default source: the main checkout's shared artifacts/stub/ (ADR-042).
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
shared="$(dirname "$(git -C "$app_dir" rev-parse --path-format=absolute --git-common-dir)")/artifacts"
models=(LiveScopeEncoder LiveScopeTopK LiveScopeTail)

case "${1:---stub}" in
  --stub) source_dir="$shared/stub" ;;
  --stub-196) source_dir="$shared/stub-196" ;;
  -h|--help) sed -n '2,6p' "$0"; exit 0 ;;
  -*) echo "unknown option $1" >&2; exit 2 ;;
  *) source_dir="$(cd "$1" && pwd)" ;;
esac

missing=()
for model in "${models[@]}"; do
  [[ -d "$source_dir/$model.mlpackage" ]] || missing+=("$model.mlpackage")
done
[[ -f "$source_dir/FeatureCatalog/catalog.json" ]] || missing+=("FeatureCatalog/catalog.json")
if (( ${#missing[@]} )); then
  echo "error: $source_dir is not a complete artifact set; missing: ${missing[*]}" >&2
  exit 1
fi

target="$app_dir/Artifacts"
rm -rf "$target"
mkdir -p "$target"
for model in "${models[@]}"; do
  ditto "$source_dir/$model.mlpackage" "$target/$model.mlpackage"
done
ditto "$source_dir/FeatureCatalog" "$target/FeatureCatalog"
if [[ -d "$source_dir/fixtures" ]]; then
  ditto "$source_dir/fixtures" "$target/fixtures"
fi
echo "$source_dir" > "$target/SOURCE"

(cd "$app_dir" && xcodegen generate --quiet)
echo "fetched $(du -sh "$target" | cut -f1) from $source_dir into $target"
