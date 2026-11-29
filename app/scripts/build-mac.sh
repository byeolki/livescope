#!/usr/bin/env bash
# Builds the Debug LiveScopeMac app signed with the owner's team and prints its path; it does not launch it.
#
# Usage: scripts/build-mac.sh [<artifact-set> | --stub | --stub-196]
#   Without an argument it uses the set already in app/Artifacts.
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
derived="$app_dir/build/mac"
team="$("$app_dir/scripts/signing-team.sh")"

if [[ $# -gt 0 ]]; then "$app_dir/scripts/fetch-artifacts.sh" "$1"; fi
[[ -f "$app_dir/Artifacts/SOURCE" ]] || { echo "error: app/Artifacts is empty; pass an artifact set" >&2; exit 1; }
xcodebuild build -project "$app_dir/LiveScope.xcodeproj" -scheme LiveScopeMac -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$derived" -allowProvisioningUpdates -quiet
app="$derived/Build/Products/Debug/LiveScopeMac.app"
"$app_dir/scripts/check-app-bundle.sh" "$app"

signed_team="$(codesign -dv "$app" 2>&1 | sed -nE 's/^TeamIdentifier=(.*)$/\1/p')"
if [[ "$signed_team" != "$team" ]]; then
  echo "error: the app is signed by team '${signed_team:-none}', expected $team" >&2
  exit 1
fi
echo "built $app (team $team, models: $(cat "$app_dir/Artifacts/SOURCE"))"
echo "launch it with: open \"$app\""
