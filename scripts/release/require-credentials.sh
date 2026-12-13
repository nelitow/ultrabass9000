#!/bin/bash
# Refuses to go any further unless every signing and notarization credential is present.
#
# An unsigned or un-notarized build of this app is worse than no build: it launches, looks normal,
# and captures silence, because macOS only grants audio capture to properly signed apps. So the
# release pipeline checks for all of these up front and stops with a list of what is missing,
# rather than discovering a gap halfway through and shipping whatever it had.
set -euo pipefail

required=(
  APPLE_TEAM_ID              # repository variable: the 10-character team of the Developer ID cert
  DEVELOPER_ID_P12_BASE64    # secret: base64 of the exported "Developer ID Application" .p12
  DEVELOPER_ID_P12_PASSWORD  # secret: the password chosen when exporting that .p12
  NOTARY_API_KEY_P8_BASE64   # secret: base64 of the App Store Connect API key (AuthKey_XXXX.p8)
  NOTARY_API_KEY_ID          # secret: that key's Key ID
  NOTARY_API_ISSUER_ID       # secret: the Issuer ID shown above the keys list
  SPARKLE_ED_PRIVATE_KEY     # secret: the private key exported with `generate_keys -x`
  SPARKLE_PUBLIC_ED_KEY      # repository variable: the public key `generate_keys` prints
)

missing=()
for name in "${required[@]}"; do
  if [[ -z "${!name:-}" ]]; then
    missing+=("$name")
  fi
done

if (( ${#missing[@]} > 0 )); then
  for name in "${missing[@]}"; do
    echo "::error::Missing release credential: $name"
  done
  echo "Refusing to build a release: ${#missing[@]} of ${#required[@]} credentials are missing." >&2
  echo "Nothing was built or published. See READY.md for how to create each one." >&2
  exit 1
fi

if [[ ! "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "::error::APPLE_TEAM_ID must be the 10-character team ID, got '$APPLE_TEAM_ID'."
  exit 1
fi

echo "All ${#required[@]} release credentials are present."
