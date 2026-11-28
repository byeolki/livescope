#!/usr/bin/env bash
# Builds the Debug iOS app with the owner's signing team and installs it on a connected iPhone (owner-run,
# 12/2 with the stub models, 12/5 with the real ones).
#
# Usage: scripts/install-device.sh [--stub | --stub-196 | <artifact-set>] [<device-udid>]
#   Needs app/Config/Signing.local.xcconfig with DEVELOPMENT_TEAM (copy Signing.local.xcconfig.example).
#   Without a UDID, installs on the first connected iPhone that `xcrun devicectl list devices` reports.
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
artifacts="${1:---stub}"
device="${2:-}"
derived="$app_dir/build/device"

if ! grep -Eq '^DEVELOPMENT_TEAM *= *[A-Z0-9]{10}' "$app_dir/Config/Signing.local.xcconfig" 2>/dev/null; then
  echo "error: set DEVELOPMENT_TEAM in app/Config/Signing.local.xcconfig (see Signing.local.xcconfig.example)" >&2
  exit 1
fi

"$app_dir/scripts/fetch-artifacts.sh" "$artifacts"
xcodebuild build -project "$app_dir/LiveScope.xcodeproj" -scheme LiveScope -configuration Debug \
  -destination 'generic/platform=iOS' -derivedDataPath "$derived" -allowProvisioningUpdates -quiet
app="$derived/Build/Products/Debug-iphoneos/LiveScope.app"
"$app_dir/scripts/check-app-bundle.sh" "$app"

if [[ -z "$device" ]]; then
  listing="$(mktemp)"
  xcrun devicectl list devices --json-output "$listing" >/dev/null
  device="$(python3 -I -c 'import json,sys
devices=json.load(open(sys.argv[1]))["result"]["devices"]
phones=[d for d in devices if d["hardwareProperties"].get("deviceType")=="iPhone" and d["connectionProperties"].get("tunnelState")!="unavailable"]
print(phones[0]["hardwareProperties"]["udid"] if phones else "")' "$listing")"
  rm -f "$listing"
fi
if [[ -z "$device" ]]; then
  echo "error: no connected iPhone found; connect it, unlock it, and trust this Mac" >&2
  exit 1
fi

xcrun devicectl device install app --device "$device" "$app"
echo "installed $(du -sh "$app" | cut -f1) on $device from $(cat "$app_dir/Artifacts/SOURCE")"
echo "open LiveScope on the phone and follow the numbered script in docs/plans/livescope-w1-app.report.md"
