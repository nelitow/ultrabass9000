#!/bin/bash
# Builds an unsigned Release archive and copies the app out of it.
#
# Usage: build.sh <version> <build-number>
#   version        the marketing version, e.g. 0.2.0 (CFBundleShortVersionString)
#   build-number   a number that only ever goes up (CFBundleVersion). Sparkle compares this one,
#                  so a release that reuses or lowers it is never offered as an update.
#
# Optional environment:
#   APPLE_TEAM_ID          passed through as DEVELOPMENT_TEAM
#   SPARKLE_PUBLIC_ED_KEY  baked into Info.plist as SUPublicEDKey
#
# Signing happens afterwards in sign.sh, so the same build can be signed with a Developer ID in the
# release workflow, an Apple Development identity on a laptop, or ad hoc in CI.
#
# Output: dist/UltraBass9000.xcarchive, dist/UltraBass9000.app, dist/DerivedData
set -euo pipefail

version="${1:?usage: build.sh <version> <build-number>}"
build_number="${2:?usage: build.sh <version> <build-number>}"
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "version must look like 1.2.3, got '$version'" >&2; exit 1; }
[[ "$build_number" =~ ^[0-9]+$ ]] || { echo "build number must be an integer, got '$build_number'" >&2; exit 1; }

root="$(cd "$(dirname "$0")/../.." && pwd)"
dist="$root/dist"
cd "$root"
rm -rf "$dist/UltraBass9000.xcarchive" "$dist/UltraBass9000.app"
mkdir -p "$dist"

xcodegen generate

xcodebuild \
  -project UltraBass9000.xcodeproj \
  -scheme UltraBass9000 \
  -configuration Release \
  -destination 'generic/platform=macOS' \
  -derivedDataPath "$dist/DerivedData" \
  -archivePath "$dist/UltraBass9000.xcarchive" \
  MARKETING_VERSION="$version" \
  CURRENT_PROJECT_VERSION="$build_number" \
  DEVELOPMENT_TEAM="${APPLE_TEAM_ID:-}" \
  SPARKLE_PUBLIC_ED_KEY="${SPARKLE_PUBLIC_ED_KEY:-}" \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY="" \
  archive

ditto "$dist/UltraBass9000.xcarchive/Products/Applications/UltraBass9000.app" "$dist/UltraBass9000.app"

plist="$dist/UltraBass9000.app/Contents/Info.plist"
echo "Built $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")" \
     "($(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")) at $dist/UltraBass9000.app"
