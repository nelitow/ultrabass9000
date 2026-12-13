#!/bin/bash
# Packages a signed app as a zip (for Sparkle) and a DMG (for people and Homebrew).
#
# Usage: package.sh <path/to/UltraBass9000.app> <version> <identity> [keychain]
# Output: dist/UltraBass9000-<version>.zip and dist/UltraBass9000-<version>.dmg (signed).
#
# The zip is made with `ditto -c -k --keepParent`, which keeps the extended attributes, symlinks
# and the stapled ticket that `zip` drops. Run it again after stapling the app so the zip carries
# the ticket. The DMG still has to be notarized and stapled on its own afterwards.
set -euo pipefail

app="${1:?usage: package.sh <app> <version> <identity> [keychain]}"
version="${2:?usage: package.sh <app> <version> <identity> [keychain]}"
identity="${3:?usage: package.sh <app> <version> <identity> [keychain]}"
keychain="${4:-}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
dist="$root/dist"
zip="$dist/UltraBass9000-$version.zip"
dmg="$dist/UltraBass9000-$version.dmg"

rm -f "$zip" "$dmg"
ditto -c -k --sequesterRsrc --keepParent "$app" "$zip"

staging="$(mktemp -d -t ub9k-dmg)"
trap 'rm -rf "$staging"' EXIT
ditto "$app" "$staging/UltraBass9000.app"
ln -s /Applications "$staging/Applications"
# Volume names cannot contain a colon (it is the HFS path separator), hence no "ULTRABASS:9000".
hdiutil create -volname "UltraBass9000" -srcfolder "$staging" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null

args=(--force --sign "$identity")
if [[ "$identity" == "-" ]]; then args+=(--timestamp=none); else args+=(--timestamp); fi
[[ -n "$keychain" ]] && args+=(--keychain "$keychain")
codesign "${args[@]}" "$dmg"
codesign --verify --strict --verbose=2 "$dmg"

ls -l "$zip" "$dmg"
