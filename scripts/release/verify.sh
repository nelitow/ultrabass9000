#!/bin/bash
# `check && pass || fail` is safe throughout: pass only echoes and cannot fail.
# shellcheck disable=SC2015,SC2001
# Checks a built app (and optionally its zip and DMG) before anything is published.
#
# Usage: verify.sh [--release] <app> [zip] [dmg]
#
# Always checked: strict signature verification, the hardened runtime on the app and every
# nested Sparkle binary, the entitlements, and the Info.plist keys without which TCC never prompts.
# With --release, additionally: a Developer ID signature for $APPLE_TEAM_ID, a secure timestamp,
# Gatekeeper acceptance as notarized (spctl), stapled tickets, and the Sparkle public key matching
# $SPARKLE_PUBLIC_ED_KEY. Without --release, a build signed with an Apple Development identity or
# ad hoc passes, which is what local and CI smoke tests use.
set -euo pipefail

release=0
if [[ "${1:-}" == "--release" ]]; then release=1; shift; fi
app="${1:?usage: verify.sh [--release] <app> [zip] [dmg]}"
zip="${2:-}"
dmg="${3:-}"

failures=0
pass() { echo "  ok    $*"; }
fail() { echo "  FAIL  $*"; echo "::error::$*"; failures=$((failures + 1)); }

echo "== Signature"
if codesign --verify --deep --strict --verbose=2 "$app" 2>&1; then pass "codesign --verify --deep --strict"; else fail "codesign --verify --deep --strict failed"; fi

sparkle="$app/Contents/Frameworks/Sparkle.framework"
code_paths=("$app")
if [[ -d "$sparkle" ]]; then
  code_paths+=("$sparkle" "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app")
  for xpc in "$sparkle"/Versions/B/XPCServices/*.xpc; do [[ -e "$xpc" ]] && code_paths+=("$xpc"); done
else
  fail "Sparkle.framework is not embedded"
fi

for path in "${code_paths[@]}"; do
  name="${path#"$app"/}"
  [[ "$path" == "$app" ]] && name="$(basename "$app")"
  details=$(codesign -dvvv "$path" 2>&1 || true)
  if echo "$details" | grep -Eq '^CodeDirectory.*flags=0x[0-9a-f]*\(.*runtime'; then
    pass "hardened runtime: $name"
  else
    fail "no hardened runtime: $name"
  fi
  if (( release )); then
    if echo "$details" | grep -q '^Authority=Developer ID Application: ' \
       && echo "$details" | grep -qx "TeamIdentifier=${APPLE_TEAM_ID:?}"; then
      pass "Developer ID ($APPLE_TEAM_ID): $name"
    else
      fail "not signed with Developer ID Application for $APPLE_TEAM_ID: $name"
    fi
    if echo "$details" | grep -q '^Timestamp='; then pass "secure timestamp: $name"; else fail "no secure timestamp: $name"; fi
  fi
done

echo "== Entitlements"
entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null | plutil -convert xml1 -o - - 2>/dev/null || true)
ent_value() { echo "$entitlements" | /usr/bin/python3 -c 'import plistlib,sys; d=plistlib.loads(sys.stdin.buffer.read() or b"<plist><dict/></plist>"); print(d.get(sys.argv[1]))' "$1"; }
[[ "$(ent_value com.apple.security.device.audio-input)" == "True" ]] \
  && pass "com.apple.security.device.audio-input = true (needed under the hardened runtime by the tap and the mic)" \
  || fail "com.apple.security.device.audio-input is missing: no capture prompt, the tap and auto-sync get silence"
[[ "$(ent_value com.apple.security.get-task-allow)" == "None" ]] \
  && pass "no com.apple.security.get-task-allow" \
  || fail "com.apple.security.get-task-allow is set: notarization rejects it"
[[ "$(ent_value com.apple.security.app-sandbox)" != "True" ]] \
  && pass "not sandboxed (aggregate devices and the volume-key event tap need that)" \
  || fail "app sandbox is on"

echo "== Info.plist"
plist="$app/Contents/Info.plist"
key() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist" 2>/dev/null || true; }
for k in NSAudioCaptureUsageDescription NSMicrophoneUsageDescription SUFeedURL; do
  [[ -n "$(key "$k")" ]] && pass "$k present" || fail "$k missing"
done
echo "  info  version $(key CFBundleShortVersionString) ($(key CFBundleVersion)), bundle id $(key CFBundleIdentifier)"
if [[ -n "${EXPECT_VERSION:-}" ]]; then
  [[ "$(key CFBundleShortVersionString)" == "$EXPECT_VERSION" ]] && pass "version is $EXPECT_VERSION" || fail "version is $(key CFBundleShortVersionString), expected $EXPECT_VERSION"
fi
if (( release )); then
  [[ -n "$(key SUPublicEDKey)" && "$(key SUPublicEDKey)" == "${SPARKLE_PUBLIC_ED_KEY:?}" ]] \
    && pass "SUPublicEDKey matches SPARKLE_PUBLIC_ED_KEY" \
    || fail "SUPublicEDKey is empty or does not match SPARKLE_PUBLIC_ED_KEY: updates could never be verified"
fi

if (( release )); then
  echo "== Gatekeeper"
  # With assessments disabled, spctl "accepts" everything and proves nothing.
  if spctl --status 2>&1 | grep -q 'disabled'; then
    fail "Gatekeeper assessments are disabled on this machine (sudo spctl --global-enable), so spctl cannot vouch for anything"
  fi
  out=$(syspolicy_check distribution "$app" 2>&1 || true); echo "$out" | sed 's/^/        /'
  echo "$out" | grep -q 'passed all pre-distribution checks' \
    && pass "syspolicy_check distribution passes" || fail "syspolicy_check distribution reports problems"
  out=$(spctl --assess --type execute -vvv "$app" 2>&1 || true); echo "$out" | sed 's/^/        /'
  echo "$out" | grep -q 'accepted' && echo "$out" | grep -q 'source=Notarized Developer ID' \
    && pass "spctl accepts the app as Notarized Developer ID" || fail "spctl does not accept the app as notarized"
  xcrun stapler validate "$app" >/dev/null 2>&1 && pass "ticket stapled to the app" || fail "no ticket stapled to the app"
fi

if [[ -n "$zip" ]]; then
  echo "== Zip"
  unpacked="$(mktemp -d -t ub9k-zip)"
  ditto -x -k "$zip" "$unpacked"
  inner="$unpacked/$(basename "$app")"
  codesign --verify --deep --strict "$inner" 2>/dev/null && pass "app inside the zip verifies" || fail "app inside the zip does not verify"
  if (( release )); then
    xcrun stapler validate "$inner" >/dev/null 2>&1 && pass "app inside the zip carries the ticket" || fail "app inside the zip has no ticket"
  fi
  rm -rf "$unpacked"
fi

if [[ -n "$dmg" ]]; then
  echo "== DMG"
  codesign --verify --strict --verbose=2 "$dmg" 2>/dev/null && pass "DMG signature verifies" || fail "DMG signature does not verify"
  if (( release )); then
    out=$(spctl --assess --type open --context context:primary-signature -vvv "$dmg" 2>&1 || true); echo "$out" | sed 's/^/        /'
    echo "$out" | grep -q 'accepted' && echo "$out" | grep -q 'source=Notarized Developer ID' \
      && pass "spctl accepts the DMG as Notarized Developer ID" || fail "spctl does not accept the DMG as notarized"
    xcrun stapler validate "$dmg" >/dev/null 2>&1 && pass "ticket stapled to the DMG" || fail "no ticket stapled to the DMG"
  fi
fi

echo
if (( failures > 0 )); then
  echo "$failures check(s) failed."
  exit 1
fi
echo "All checks passed$( (( release )) && echo ' (release mode)')."
