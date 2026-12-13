#!/bin/bash
# Removes the throwaway signing keychain. Safe to run when it was never created.
set -uo pipefail
keychain="${1:?usage: delete-keychain.sh <keychain-path>}"
if [[ -f "$keychain" ]]; then
  security delete-keychain "$keychain" && echo "Deleted $keychain"
else
  echo "No keychain at $keychain, nothing to delete."
fi
