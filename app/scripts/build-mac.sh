#!/usr/bin/env bash
# Builds the Debug LiveScopeMac app for the owner's webcam check and prints its path; it does not launch it.
#
# Usage: scripts/build-mac.sh [--stub | --stub-196 | <artifact-set>]
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
derived="$app_dir/build/mac"

"$app_dir/scripts/fetch-artifacts.sh" "${1:---stub}"
xcodebuild build -project "$app_dir/LiveScope.xcodeproj" -scheme LiveScopeMac -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath "$derived" -quiet
app="$derived/Build/Products/Debug/LiveScopeMac.app"
"$app_dir/scripts/check-app-bundle.sh" "$app"
echo "built $app"
echo "launch it with: open \"$app\""
