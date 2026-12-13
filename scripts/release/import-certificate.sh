#!/bin/bash
# Imports the Developer ID Application certificate into a throwaway keychain.
#
# Usage: import-certificate.sh <keychain-path>
# Needs DEVELOPER_ID_P12_BASE64, DEVELOPER_ID_P12_PASSWORD and APPLE_TEAM_ID in the environment.
# Prints the SHA-1 of the signing identity on stdout, and nothing else, so callers can capture it.
# The keychain is removed by delete-keychain.sh, which the workflow runs even when a step fails.
set -euo pipefail

keychain="${1:?usage: import-certificate.sh <keychain-path>}"
keychain_password="$(uuidgen)"
p12="$(mktemp -t devid).p12"
trap 'rm -f "$p12"' EXIT

printf '%s' "$DEVELOPER_ID_P12_BASE64" | base64 --decode > "$p12"

security create-keychain -p "$keychain_password" "$keychain" >&2
security set-keychain-settings -lut 21600 "$keychain" >&2
security unlock-keychain -p "$keychain_password" "$keychain" >&2
security import "$p12" -k "$keychain" -P "$DEVELOPER_ID_P12_PASSWORD" -f pkcs12 \
  -T /usr/bin/codesign -T /usr/bin/security >&2
# Without this, codesign stalls on an invisible "allow access to this key" prompt.
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$keychain_password" "$keychain" >/dev/null
# Prepend to the search list so codesign can find the identity; keep the existing entries.
existing=$(security list-keychains -d user | sed -e 's/^[[:space:]]*"//' -e 's/"$//')
# shellcheck disable=SC2086
security list-keychains -d user -s "$keychain" $existing >&2

identities=$(security find-identity -v -p codesigning "$keychain")
echo "$identities" >&2
line=$(echo "$identities" | grep "\"Developer ID Application: .*($APPLE_TEAM_ID)\"" | head -1 || true)
if [[ -z "$line" ]]; then
  echo "::error::The .p12 holds no valid 'Developer ID Application' identity for team $APPLE_TEAM_ID." >&2
  echo "An 'Apple Development' or 'Apple Distribution' certificate cannot be notarized for download." >&2
  exit 1
fi
echo "$line" | awk '{print $2}'
