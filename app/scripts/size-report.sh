#!/usr/bin/env bash
# SC11 size report: archives the iOS app in Release with the owner's team (nothing is installed) and prints the app,
# model and catalog sizes against the 150 MB budget.
#
# Usage: scripts/size-report.sh   (uses the artifact set in app/Artifacts)
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
out="$app_dir/build/size-report"
budget_mb=150
"$app_dir/scripts/signing-team.sh" >/dev/null
[[ -f "$app_dir/Artifacts/SOURCE" ]] || { echo "error: app/Artifacts is empty" >&2; exit 1; }

rm -rf "$out"
xcodebuild archive -project "$app_dir/LiveScope.xcodeproj" -scheme LiveScope -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$out/LiveScope.xcarchive" -allowProvisioningUpdates -quiet
app="$out/LiveScope.xcarchive/Products/Applications/LiveScope.app"
"$app_dir/scripts/check-app-bundle.sh" "$app" >/dev/null

mb() { du -sk "$1" | awk '{printf "%.1f", $1 / 1024}'; }
total="$(mb "$app")"
echo "models: $(cat "$app_dir/Artifacts/SOURCE")"
for part in LiveScopeEncoder.mlmodelc LiveScopeTopK.mlmodelc LiveScopeTail.mlmodelc FeatureCatalog; do
  printf "  %-26s %7s MB\n" "$part" "$(mb "$app/$part")"
done
printf "  %-26s %7s MB\n" "LiveScope.app (installed)" "$total"
if awk -v t="$total" -v b="$budget_mb" 'BEGIN { exit !(t <= b) }'; then
  echo "SC11: pass (<= $budget_mb MB)"
else
  echo "SC11: FAIL (> $budget_mb MB)"
  exit 1
fi
