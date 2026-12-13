#!/bin/bash
# Signs the update zip with Sparkle's EdDSA key and writes the appcast for this release.
#
# Usage: appcast.sh <zip> <version> <build-number> <tag>
# Needs SPARKLE_ED_PRIVATE_KEY (piped to sign_update on stdin, never written to disk) and
# SPARKLE_PUBLIC_ED_KEY (to prove the two keys belong together before anything ships).
# Output: dist/appcast.xml
#
# The appcast is uploaded as an asset of the release itself, and the app's SUFeedURL points at
# releases/latest/download/appcast.xml, so publishing a release is all it takes to offer an update.
set -euo pipefail

zip="${1:?usage: appcast.sh <zip> <version> <build-number> <tag>}"
version="${2:?}"
build_number="${3:?}"
tag="${4:?}"
root="$(cd "$(dirname "$0")/../.." && pwd)"
dist="$root/dist"
repo="${GITHUB_REPOSITORY:-nelitow/ultrabass9000}"

sign_update=$(find "$dist/DerivedData/SourcePackages/artifacts" -path '*/Sparkle/bin/sign_update' -type f | head -1)
[[ -x "$sign_update" ]] || { echo "::error::sign_update not found; run build.sh first." >&2; exit 1; }

signature=$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$sign_update" --ed-key-file - -p "$zip")
length=$(stat -f%z "$zip")
swift "$root/scripts/release/verify-ed-signature.swift" "$SPARKLE_PUBLIC_ED_KEY" "$signature" "$zip"

name=$(basename "$zip")
release_url="https://github.com/$repo/releases/tag/$tag"
download_url="https://github.com/$repo/releases/download/$tag/$name"
pub_date=$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')

cat > "$dist/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>ULTRABASS:9000</title>
    <link>https://nelitow.github.io/ultrabass9000/</link>
    <description>Updates for ULTRABASS:9000</description>
    <language>en</language>
    <item>
      <title>ULTRABASS:9000 $version</title>
      <link>$release_url</link>
      <sparkle:version>$build_number</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
      <sparkle:fullReleaseNotesLink>$release_url</sparkle:fullReleaseNotesLink>
      <description><![CDATA[<p>ULTRABASS:9000 $version. The full list of changes is on the <a href="$release_url">release page</a>.</p>]]></description>
      <pubDate>$pub_date</pubDate>
      <enclosure url="$download_url" length="$length" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
xmllint --noout "$dist/appcast.xml"
echo "Wrote $dist/appcast.xml for $version ($build_number)"
