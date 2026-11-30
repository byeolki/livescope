#!/usr/bin/env bash
# Archives LiveScopeMac in Release and zips it for the GitHub Release (ADR-022: no Developer ID, no notarisation).
# Signs ad hoc ("-"): Apple-silicon Macs refuse to run code with no signature at all, and an ad-hoc signature
# needs no keychain identity. Keeps the sandbox and camera entitlements. Never launches the app.
# arm64 only, for every target in the archive (05 section 10: Apple-silicon Macs; Float16 does not exist on Intel).
#
# Bundles the 4 Open Images sample photos and their attributions.json via fetch-sample-photos.sh.
#
# Usage: scripts/package-mac.sh [--stub | <artifact-set>]   (default: the set already in app/Artifacts)
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
out="$app_dir/build/mac-release"
if [[ $# -gt 0 ]]; then "$app_dir/scripts/fetch-artifacts.sh" "$1"; fi
# The release ships sample mode for judges without a webcam; About credits each photo (CC BY 2.0).
"$app_dir/scripts/fetch-sample-photos.sh"

rm -rf "$out"
mkdir -p "$out"
xcodebuild archive -project "$app_dir/LiveScope.xcodeproj" -scheme LiveScopeMac -configuration Release \
  -destination 'generic/platform=macOS' -archivePath "$out/LiveScopeMac.xcarchive" \
  ARCHS=arm64 CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= -quiet

app="$out/LiveScopeMac.xcarchive/Products/Applications/LiveScopeMac.app"
# Everything the app ships, sample photos and their credits included, comes from the build's resources; nothing is
# added to the bundle from here on.
"$app_dir/scripts/check-app-bundle.sh" "$app"
[[ -f "$app/Contents/Resources/SamplePhotos/attributions.json" ]] || { echo "error: sample photo credits missing from the app" >&2; exit 1; }

# Extended attributes (provenance, quarantine, Finder info) picked up from the sources become `._*` AppleDouble files
# when zipped, and a bundle with files added after signing reads as "damaged" in Gatekeeper. Strip them, then sign
# last with the flags and entitlements Xcode produced (ad hoc, no hardened runtime, sandbox + camera).
find "$app" -exec xattr -c {} +  # per file: this macOS's xattr has no -r
entitlements="$out/entitlements.plist"
codesign -d --entitlements - --xml "$app" > "$entitlements" 2>/dev/null
grep -q "com.apple.security.device.camera" "$entitlements" || { echo "error: camera entitlement missing from the archived app" >&2; exit 1; }
codesign --force --deep --sign - --entitlements "$entitlements" --timestamp=none "$app"
codesign --verify --deep --strict -vv "$app"

zip="$out/LiveScope-mac-$(cat "$app_dir/Artifacts/SOURCE" | sed -E 's#.*/([^/ ]+).*#\1#').zip"
ditto -c -k --norsrc --noextattr --keepParent "$app" "$zip"
"$app_dir/scripts/verify-mac-zip.sh" "$zip"
echo "app $(du -sh "$app" | cut -f1), zip $(du -h "$zip" | cut -f1): $zip"
