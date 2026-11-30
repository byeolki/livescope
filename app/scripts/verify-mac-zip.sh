#!/usr/bin/env bash
# Verifies a LiveScope Mac release zip the way a downloader receives it, without ever opening or launching the app.
# Fails unless, on a fresh `ditto -x -k` extraction:
#   - the archive and the extraction contain no AppleDouble (`._*`) or `__MACOSX` entries;
#   - `codesign --verify --deep --strict` passes and the identifier is me.byeolki.livescope.mac;
#   - the signed entitlements keep the sandbox and the camera;
#   - with a quarantine attribute added (as a browser download gets), Gatekeeper rejects the app only for being
#     unnotarised, never as damaged ("a sealed resource is missing or invalid", "file added", "invalid signature").
#
# Usage: scripts/verify-mac-zip.sh <LiveScope-mac-*.zip>
set -euo pipefail

expected_identifier="me.byeolki.livescope.mac"
damaged_pattern="sealed resource|file added|invalid signature|modified|damaged|not valid|code object is not signed"
zip="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
work="$(mktemp -d -t livescope-verify)"
trap 'rm -rf "$work"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

echo "== zip: $zip ($(du -h "$zip" | cut -f1), sha256 $(shasum -a 256 "$zip" | cut -c1-16))"
if zipinfo -1 "$zip" | grep -E '(^|/)(\._|__MACOSX)' | head -5 | grep -q .; then
  fail "the archive lists AppleDouble or __MACOSX entries"
fi
echo "ok: no ._* or __MACOSX entries in the archive listing"

ditto -x -k "$zip" "$work/x"
app="$work/x/LiveScopeMac.app"
[[ -d "$app" ]] || fail "LiveScopeMac.app is not at the top of the archive"
stray="$(find "$work/x" \( -name '._*' -o -name '__MACOSX' \) | head -5)"
[[ -z "$stray" ]] || fail "AppleDouble files after extraction: $stray"
echo "ok: no ._* or __MACOSX files after ditto -x -k"

echo "== codesign --verify --deep --strict -vv"
codesign --verify --deep --strict -vv "$app" 2>&1 | tee "$work/verify.txt"
grep -q "satisfies its Designated Requirement" "$work/verify.txt" || fail "strict deep signature verification"

echo "== codesign -dvv"
codesign -dvv "$app" 2>&1 | grep -E '^(Identifier|Format|CodeDirectory|Signature|TeamIdentifier|Sealed Resources)' | tee "$work/display.txt"
grep -qx "Identifier=$expected_identifier" "$work/display.txt" || fail "identifier is not $expected_identifier"
entitlements="$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"
for key in com.apple.security.app-sandbox com.apple.security.device.camera; do
  grep -q "$key" <<<"$entitlements" || fail "entitlement $key missing"
done
echo "ok: sandbox and camera entitlements signed"

echo "== Gatekeeper on a quarantined copy (assessment only, nothing is opened)"
ditto "$app" "$work/q/LiveScopeMac.app"
xattr -w com.apple.quarantine "0081;$(printf '%x' "$(date +%s)");Safari;" "$work/q/LiveScopeMac.app"
spctl -a -t exec -vv "$work/q/LiveScopeMac.app" > "$work/spctl.txt" 2>&1 || true
sed 's#^.*/LiveScopeMac.app#LiveScopeMac.app#' "$work/spctl.txt"
grep -qiE "$damaged_pattern" "$work/spctl.txt" && fail "spctl reports the app as damaged"
grep -q "rejected" "$work/spctl.txt" || fail "expected spctl to reject an unnotarised app; got something else"
echo "ok: spctl rejects it only as an unidentified, unnotarised app"

if command -v syspolicy_check >/dev/null; then
  syspolicy_check distribution "$work/q/LiveScopeMac.app" > "$work/syspolicy.txt" 2>&1 || true
  grep -E "Error$|Full Error|App has|passed" "$work/syspolicy.txt" | sed 's/^ *//' | sort | uniq -c
  grep -qiE "File added|sealed resource|invalid signature|Codesign Error" "$work/syspolicy.txt" \
    && fail "syspolicy_check reports a codesign error"
  echo "ok: syspolicy_check lists no codesign error (notarisation findings are expected: ADR-022)"
fi
echo "PASS: $zip"
