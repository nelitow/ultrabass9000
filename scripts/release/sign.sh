#!/bin/bash
# Signs the app from the inside out with the hardened runtime and a secure timestamp.
#
# Usage: sign.sh <path/to/UltraBass9000.app> <identity> [keychain]
#   identity   a SHA-1 or name from `security find-identity -v -p codesigning`, or "-" for ad hoc
#              (ad hoc is for CI smoke tests only; such a build captures silence)
#
# Inside out, never `codesign --deep`: --deep applies one set of options to every nested binary,
# and Sparkle's Downloader.xpc has its own entitlements that must be kept. This is the order
# Sparkle documents for signing outside of Xcode's export.
set -euo pipefail

app="${1:?usage: sign.sh <app> <identity> [keychain]}"
identity="${2:?usage: sign.sh <app> <identity> [keychain]}"
keychain="${3:-}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
entitlements="$root/Sources/UltraBass9000/Resources/UltraBass9000.entitlements"

args=(--force --options runtime --sign "$identity")
if [[ "$identity" == "-" ]]; then
  args+=(--timestamp=none)
else
  args+=(--timestamp)
fi
[[ -n "$keychain" ]] && args+=(--keychain "$keychain")

sparkle="$app/Contents/Frameworks/Sparkle.framework"
if [[ -d "$sparkle" ]]; then
  version_dir="$sparkle/Versions/B"
  for xpc in "$version_dir"/XPCServices/*.xpc; do
    [[ -e "$xpc" ]] || continue
    codesign "${args[@]}" --preserve-metadata=entitlements "$xpc"
  done
  [[ -e "$version_dir/Autoupdate" ]] && codesign "${args[@]}" "$version_dir/Autoupdate"
  [[ -e "$version_dir/Updater.app" ]] && codesign "${args[@]}" "$version_dir/Updater.app"
  codesign "${args[@]}" "$sparkle"
fi

# Anything else Xcode embedded (none today, but a new dependency must not slip through unsigned).
find "$app/Contents/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) \
  ! -name Sparkle.framework -print0 2>/dev/null |
  while IFS= read -r -d '' nested; do codesign "${args[@]}" "$nested"; done

codesign "${args[@]}" --entitlements "$entitlements" "$app"

codesign --verify --deep --strict --verbose=2 "$app"
