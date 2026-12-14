#!/bin/bash
# Submits a zip or DMG to Apple's notary service, waits, and staples the ticket.
#
# Usage: notarize.sh <file-to-submit> <path-to-staple>
#   For the app: submit a ditto zip of it, staple the .app itself (a zip cannot hold a ticket).
#   For the DMG: submit and staple the same DMG.
#
# Needs NOTARY_API_KEY_P8_BASE64, NOTARY_API_KEY_ID and NOTARY_API_ISSUER_ID. On rejection it prints
# Apple's log, which names the exact binary and reason (usually a missing timestamp, hardened
# runtime, or a get-task-allow entitlement).
set -euo pipefail

submission="${1:?usage: notarize.sh <file-to-submit> <path-to-staple>}"
staple_target="${2:?usage: notarize.sh <file-to-submit> <path-to-staple>}"

key="$(mktemp -t notary).p8"
trap 'rm -f "$key"' EXIT
printf '%s' "$NOTARY_API_KEY_P8_BASE64" | base64 --decode > "$key"
auth=(--key "$key" --key-id "$NOTARY_API_KEY_ID" --issuer "$NOTARY_API_ISSUER_ID")

echo "Submitting $(basename "$submission") for notarization…"
result=$(xcrun notarytool submit "$submission" "${auth[@]}" --wait --timeout 45m --output-format json)
echo "$result"
id=$(echo "$result" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("id",""))')
status=$(echo "$result" | /usr/bin/python3 -c 'import json,sys; print(json.load(sys.stdin).get("status",""))')

if [[ "$status" != "Accepted" ]]; then
  echo "::error::Notarization of $(basename "$submission") finished with status '$status'."
  [[ -n "$id" ]] && xcrun notarytool log "$id" "${auth[@]}" || true
  exit 1
fi

xcrun stapler staple "$staple_target"
xcrun stapler validate "$staple_target"
