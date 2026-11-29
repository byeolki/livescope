#!/usr/bin/env bash
# Prints the owner's DEVELOPMENT_TEAM from app/Config/Signing.local.xcconfig, or fails with the fix.
set -euo pipefail
app_dir="$(cd "$(dirname "$0")/.." && pwd)"
team="$(sed -nE 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*([A-Z0-9]{10}).*/\1/p' "$app_dir/Config/Signing.local.xcconfig" 2>/dev/null | head -1)"
if [[ -z "$team" ]]; then
  echo "error: set DEVELOPMENT_TEAM in app/Config/Signing.local.xcconfig (see Signing.local.xcconfig.example)" >&2
  exit 1
fi
echo "$team"
