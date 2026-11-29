#!/usr/bin/env bash
# One command for the owner's device check: plug in the iPhone, unlock it, run this. It builds a signed Debug app for
# that exact iPhone, installs it and prints what to do next. It refuses to run without a connected iPhone.
#
# Usage: scripts/install-device.sh [<artifact-set> | --stub | --stub-196]
#   Without an argument it installs the set already in app/Artifacts (see app/Artifacts/SOURCE).
#   Needs app/Config/Signing.local.xcconfig with DEVELOPMENT_TEAM.
#   With several iPhones connected, LIVESCOPE_DEVICE=<udid> picks one (else an iPhone 16 Pro is preferred).
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
derived="$app_dir/build/device"
team="$("$app_dir/scripts/signing-team.sh")"

# 1. A connected, paired iPhone, before any long build.
listing="$(mktemp)"
trap 'rm -f "$listing"' EXIT
xcrun devicectl list devices --json-output "$listing" >/dev/null 2>&1 || true
read -r udid name developer_mode < <(python3 -I - "$listing" "${LIVESCOPE_DEVICE:-}" <<'PY'
import json, sys
try:
    devices = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception:
    devices = []
wanted = sys.argv[2]
candidates = []
for d in devices:
    hw, conn, props = d.get("hardwareProperties", {}), d.get("connectionProperties", {}), d.get("deviceProperties", {})
    # Simulators are listed too, with transport "sameMachine"; only a real, paired iPhone counts.
    if hw.get("deviceType") != "iPhone" or conn.get("transportType") == "sameMachine" or conn.get("pairingState") != "paired":
        continue
    # Connected now: on a cable, or with a live tunnel (Wi-Fi pairing that is currently reachable).
    if conn.get("transportType") != "wired" and conn.get("tunnelState") != "connected":
        continue
    if wanted and hw.get("udid") != wanted:
        continue
    # The target device is an iPhone 16 Pro (product type iPhone17,1); prefer it when several are connected.
    candidates.append((hw.get("productType") != "iPhone17,1", hw.get("udid", ""), props.get("name", "iPhone").replace(" ", "_"),
                       props.get("developerModeStatus", "unknown")))
if candidates:
    _, udid, name, mode = sorted(candidates)[0]
    print(udid, name, mode)
else:
    print("", "", "")
PY
)
if [[ -z "${udid:-}" ]]; then
  cat >&2 <<'MSG'
error: no paired iPhone is connected.
  1. Connect the iPhone with a cable and unlock it (simulators do not count).
  2. If it asks "Trust This Computer?", tap Trust and enter the passcode.
  3. Run this command again.
MSG
  exit 1
fi
if [[ "$developer_mode" != "enabled" ]]; then
  cat >&2 <<MSG
error: Developer Mode is off on ${name//_/ }.
  On the iPhone: Settings > Privacy & Security > Developer Mode > On, restart when asked, then run this again.
MSG
  exit 1
fi
echo "device: ${name//_/ } ($udid), team $team"

# 2. Artifacts: the given set, else what is installed.
if [[ $# -gt 0 ]]; then "$app_dir/scripts/fetch-artifacts.sh" "$1"; fi
[[ -f "$app_dir/Artifacts/SOURCE" ]] || { echo "error: app/Artifacts is empty; pass an artifact set" >&2; exit 1; }
echo "models: $(cat "$app_dir/Artifacts/SOURCE")"

# 3. Build for this iPhone; -allowProvisioningUpdates registers it with the team if needed.
xcodebuild build -project "$app_dir/LiveScope.xcodeproj" -scheme LiveScope -configuration Debug \
  -destination "id=$udid" -derivedDataPath "$derived" -allowProvisioningUpdates -quiet
app="$derived/Build/Products/Debug-iphoneos/LiveScope.app"
"$app_dir/scripts/check-app-bundle.sh" "$app"

# 4. Install.
xcrun devicectl device install app --device "$udid" "$app"
cat <<MSG

Installed LiveScope ($(du -sh "$app" | cut -f1)) on ${name//_/ }.
Next, on the iPhone:
  1. First time only: Settings > General > VPN & Device Management > "Apple Development: ..." > Trust.
     (A free development team's install expires after 7 days; run this command again to renew it.)
  2. Open LiveScope and follow the numbered script in docs/plans/livescope-w1-app.report.md
     (steps 1-3: first-launch wait, 60 s HUD screenshot on a stand, feel check).
MSG
