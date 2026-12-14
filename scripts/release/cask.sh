#!/bin/bash
# Renders Casks/ultrabass9000.rb for a release: fills in the version and the DMG's SHA-256.
#
# Usage: cask.sh <dmg> <version>
# Output: dist/ultrabass9000.rb, ready to copy into the Homebrew tap as Casks/ultrabass9000.rb.
set -euo pipefail

dmg="${1:?usage: cask.sh <dmg> <version>}"
version="${2:?usage: cask.sh <dmg> <version>}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
sha=$(shasum -a 256 "$dmg" | awk '{print $1}')

sed -e "s/^  version \".*\"/  version \"$version\"/" \
    -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" \
    "$root/Casks/ultrabass9000.rb" > "$root/dist/ultrabass9000.rb"

grep -q "version \"$version\"" "$root/dist/ultrabass9000.rb"
grep -q "sha256 \"$sha\"" "$root/dist/ultrabass9000.rb"
ruby -c "$root/dist/ultrabass9000.rb" >/dev/null
echo "Wrote $root/dist/ultrabass9000.rb (version $version, sha256 $sha)"
