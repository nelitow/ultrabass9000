# Ready to release

Everything needed for a signed, notarized, auto-updating download is built. What's missing is the
credentials only the owner can create. This file lists what was done (with the evidence), what could
**not** be verified without them or without a person at the Mac, and the exact steps to the first
release.

## What's done

| Area | Where |
|---|---|
| Signing team comes from an xcconfig, not `project.yml` | `Config/Base.xcconfig` (+ your gitignored `Config/Local.xcconfig`) |
| Tag-triggered release: build, sign, notarize, staple, verify, publish | `.github/workflows/release.yml`, `scripts/release/*.sh` |
| Refuses to run without every credential | `scripts/release/require-credentials.sh` |
| Hardened runtime, entitlements, usage strings checked before publishing | `scripts/release/verify.sh` |
| Sparkle 2.10.1 (pinned exactly) with **Check for Updates…** in the app menu | `project.yml`, `Sources/UltraBass9000/App/Updater.swift` |
| EdDSA-signed appcast, attached to each release | `scripts/release/appcast.sh` |
| Homebrew cask template, rendered per release with the real checksum | `Casks/ultrabass9000.rb`, `scripts/release/cask.sh` |
| CI still builds and tests with no secrets, and also runs the release scripts ad hoc | `.github/workflows/ci.yml` |
| Download page with SEO basics, plus a sitemap | `docs/download/index.html`, `docs/sitemap.xml` |
| README, RELEASING, ROADMAP and MARKET describe the pipeline; stale volume-key claims fixed | |

### Entitlements (`Sources/UltraBass9000/Resources/UltraBass9000.entitlements`)

| Key | Value | Why |
|---|---|---|
| `com.apple.security.app-sandbox` | `false` | Aggregate devices, enumerating all hardware, and the volume-key `CGEventTap` are all outside the sandbox. |
| `com.apple.security.device.audio-input` | `true` | Required under the hardened runtime, **by the tap as well as the auto-sync microphone** (measured, below). |

Info.plist carries `NSAudioCaptureUsageDescription` (process tap) and `NSMicrophoneUsageDescription`
(auto-sync). Accessibility (volume keys) needs no entitlement and no usage string. Release builds
never get `com.apple.security.get-task-allow` (`CODE_SIGN_INJECT_BASE_ENTITLEMENTS: NO` for Release,
and the release scripts sign with the entitlements file directly).

## Evidence

All of this was run on 2026-12-13, macOS 27.3, Xcode 27.2, on a MacBook Pro whose only audio devices
at the time were the built-in speakers and microphone.

### Tests

```
$ xcodebuild ... CODE_SIGNING_ALLOWED=NO DEVELOPMENT_TEAM="" test
Executed 123 tests, with 0 failures (0 unexpected)
** TEST SUCCEEDED **
```

CI on the pull request (Xcode 26.6 on `macos-26`): build, 123 tests, the ad-hoc package smoke test,
the credential-gate refusal check and the Gatekeeper probe (`assessments enabled`) all pass:
<https://github.com/nelitow/ultrabass9000/actions/runs/49150063708>.

### The credential gate refuses an empty environment

```
$ env -i PATH=/usr/bin:/bin bash scripts/release/require-credentials.sh; echo "exit=$?"
::error::Missing release credential: APPLE_TEAM_ID
::error::Missing release credential: DEVELOPER_ID_P12_BASE64
::error::Missing release credential: DEVELOPER_ID_P12_PASSWORD
::error::Missing release credential: NOTARY_API_KEY_P8_BASE64
::error::Missing release credential: NOTARY_API_KEY_ID
::error::Missing release credential: NOTARY_API_ISSUER_ID
::error::Missing release credential: SPARKLE_ED_PRIVATE_KEY
::error::Missing release credential: SPARKLE_PUBLIC_ED_KEY
Refusing to build a release: 8 of 8 credentials are missing.
Nothing was built or published. See READY.md for how to create each one.
exit=1
```

It's the workflow's first step after checkout, so a tag pushed without the credentials produces a
failed run and no release. CI re-checks this on every push.

### Release build signed locally with the hardened runtime

The same scripts the workflow runs, with the local "Apple Development" identity in place of a
Developer ID:

```
$ scripts/release/build.sh 0.1.0 1                       # ** ARCHIVE SUCCEEDED **, universal (x86_64 arm64)
$ scripts/release/sign.sh dist/UltraBass9000.app <Apple Development SHA-1>
$ scripts/release/package.sh dist/UltraBass9000.app 0.1.0 <same>
$ EXPECT_VERSION=0.1.0 scripts/release/verify.sh dist/UltraBass9000.app dist/UltraBass9000-0.1.0.zip dist/UltraBass9000-0.1.0.dmg
== Signature
dist/UltraBass9000.app: valid on disk
dist/UltraBass9000.app: satisfies its Designated Requirement
  ok    codesign --verify --deep --strict
  ok    hardened runtime: UltraBass9000.app
  ok    hardened runtime: Contents/Frameworks/Sparkle.framework
  ok    hardened runtime: Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate
  ok    hardened runtime: Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app
  ok    hardened runtime: Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Downloader.xpc
  ok    hardened runtime: Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices/Installer.xpc
== Entitlements
  ok    com.apple.security.device.audio-input = true
  ok    no com.apple.security.get-task-allow
  ok    not sandboxed
== Info.plist
  ok    NSAudioCaptureUsageDescription present
  ok    NSMicrophoneUsageDescription present
  ok    SUFeedURL present
  ok    version is 0.1.0
== Zip
  ok    app inside the zip verifies
== DMG
  ok    DMG signature verifies
All checks passed.
```

The same build in `--release` mode fails 12 checks, as it should: not Developer ID, not notarized,
no stapled tickets, no Sparkle key. So a build signed with anything other than a notarized
Developer ID can't get past the workflow's verify step:

```
$ APPLE_TEAM_ID=... SPARKLE_PUBLIC_ED_KEY=dummy scripts/release/verify.sh --release ...
  FAIL  not signed with Developer ID Application for ...: UltraBass9000.app     (and each nested binary)
  ok    secure timestamp: UltraBass9000.app                                      (and each nested binary)
  FAIL  SUPublicEDKey is empty or does not match SPARKLE_PUBLIC_ED_KEY
  FAIL  spctl does not accept the app as notarized
  FAIL  no ticket stapled to the app / app inside the zip / DMG
12 check(s) failed.
```

`syspolicy_check distribution` on that build reports `Notary Ticket Missing`, which is the only
blocker it finds.

### Permission prompt, and what the tap needs (TCC log)

The hardened-runtime build was copied to `/tmp`, given a throwaway bundle ID
(`com.nelitojr.UltraBass9000.hrtest`, so the owner's settings and TCC entries were untouched), and
launched through LaunchServices (`open -n … --args -UB9KAutoStart YES -UB9KLogMeters YES`) with only
the built-in speakers selected. `tccd` logged:

```
AUTHREQ_PROMPTING: msgID=534.411, service=kTCCServiceAudioCapture,
  subject=Sub:{com.nelitojr.UltraBass9000.hrtest}Resp:{... binary_path=/private/tmp/ub9k-run/UltraBass9000.app/...}
```

So **the audio-capture prompt is requested** for the hardened, signed build, attributed to the app
itself rather than to a terminal.

As a control, the same build was re-signed **without** `com.apple.security.device.audio-input`
(bundle ID `…hrtest2`):

```
Prompting policy for hardened runtime; service: kTCCServiceMicrophone requires entitlement
  com.apple.security.device.audio-input but it is missing for ... com.nelitojr.UltraBass9000.hrtest2
```

That build never got an AudioCapture prompt. So under the hardened runtime, **starting the engine
(tap + aggregate) needs `audio-input` too**, not only auto-sync's microphone. That's why the
entitlement stays and `verify.sh` fails a release without it.

Both test instances were terminated by PID afterwards. Only processes this test started were
stopped. Afterwards:

```
default output: Alto-falantes (MacBook Pro)  default input: Microfone (MacBook Pro)
device 79: Microfone (MacBook Pro)
device 72: Alto-falantes (MacBook Pro)        (no aggregate device left)
```

The owner's own `com.nelitojr.UltraBass9000` settings (three selected outputs, volume keys on) were
checked and are unchanged. The throwaway settings domains were deleted.

### Sparkle signing

Using a throwaway Ed25519 key generated in memory (nothing was written to the keychain):

```
$ SPARKLE_ED_PRIVATE_KEY=<priv> SPARKLE_PUBLIC_ED_KEY=<pub> scripts/release/appcast.sh dist/UltraBass9000-0.0.0.zip 0.0.0 1 v0.0.0
EdDSA signature matches the public key.
<enclosure url="https://github.com/nelitow/ultrabass9000/releases/download/v0.0.0/UltraBass9000-0.0.0.zip" length="2110034" type="application/octet-stream" sparkle:edSignature="e4Yl…CQ=="/>

$ SPARKLE_PUBLIC_ED_KEY=<a different public key> scripts/release/appcast.sh ...
EdDSA signature does NOT match the public key.        (exit 1)
```

So a private key that doesn't match the public key baked into the app stops the release before
it's published. Otherwise every installed copy would silently reject the update.

### Homebrew cask

`brew style` (Homebrew 7.0.16, in a throwaway local tap, removed afterwards) reports
`1 file inspected, no offenses detected` for the rendered cask.

### Website

Both pages were rendered with headless Chrome, before a release exists (build-from-source only, a
"Not yet" note, no download link) and against a mocked `releases/latest` response (download button
pointing at the `.dmg` asset, with the version). JSON-LD parses on both pages. `sitemap.xml` is
valid XML.

## What could NOT be verified

Without a human at the Mac:

- **Allowing the prompt, then non-silent capture.** The AudioCapture prompt was requested (log
  above), but nobody clicked Allow, so I couldn't show the tap delivering non-zero samples, or meter
  levels above -100 dB, in the hardened build. While the prompt is pending, the engine's main
  thread waits inside `AudioDeviceCreateIOProcIDWithBlock` (seen with `sample`), and the meter log
  stays empty.
- **Auto-sync recording from the microphone** in the hardened build. Calibration needs the running
  engine, which needs the grant above. The control run shows the microphone service is refused
  without `audio-input`, and the release build has it, but no recording was made.
- **Hearing anything.** Nobody listened.

Without the owner's credentials:

- Notarization, stapling, `spctl` reporting `source=Notarized Developer ID`, and Gatekeeper
  behaviour on another Mac.
- A real Sparkle update from one published version to the next.
- `brew install` (no tap, no release yet).

Notes from the run:

- **Gatekeeper is turned off on this Mac** (`spctl --status` → `assessments disabled`), so local
  `spctl` checks accept anything here. The workflow turns assessments on before verifying, and
  `verify.sh --release` fails if they're off. CI proves on every push that the `macos-26` runner can
  turn them on (step "Gatekeeper assessments can be turned on").
- `syspolicy_check distribution` on a notarized Developer ID app (Google Chrome) prints
  `App passed all pre-distribution checks and is ready for distribution.` and exits 0. That's the
  text `verify.sh --release` looks for.
- At launch, `tccd` logged an Apple Events request from the app
  (`kTCCServiceAppleEvents requires entitlement com.apple.security.automation.apple-events`), which
  it refused silently. Nothing in `Sources` sends Apple Events (no `NSAppleScript`, `AESend`,
  `SBApplication` or `osascript`), so it comes from a system framework. It isn't new:
  `ENABLE_HARDENED_RUNTIME` was already on for every configuration on `main`. I didn't trace which
  framework call sends it.

## Owner steps

### 1. Developer ID Application certificate

Creating a Developer ID certificate needs the **Account Holder** role on the paid account.

1. Xcode → Settings → Accounts → add the paid Apple ID → select the team → **Manage Certificates…**
   → **+** → **Developer ID Application**. (Or developer.apple.com → Certificates → **+** →
   Developer ID Application, with a CSR from Keychain Access.)
2. Keychain Access → login → My Certificates → **Developer ID Application: <Name> (<TEAMID>)** →
   right-click → **Export…** → `.p12`, with a strong password. Make sure the private key is included
   (expand the triangle: the key must be under the certificate).
3. Note the **team ID**: the 10 characters in parentheses, or
   `security find-certificate -c "Developer ID Application" -p | openssl x509 -noout -subject` → `OU=`.

### 2. App Store Connect API key (for notarization)

1. appstoreconnect.apple.com → **Users and Access** → **Integrations** → **App Store Connect API** →
   **Team Keys** → **+**. Name it e.g. "ULTRABASS notarization", access **Developer**.
2. Download `AuthKey_<KEYID>.p8`. It can be downloaded **only once**.
3. Note the **Key ID** (in the table) and the **Issuer ID** (above the table).

### 3. Sparkle EdDSA keys (once, ever)

After any build has resolved packages (for example `xcodegen generate` and then a build or
`xcodebuild -resolvePackageDependencies -derivedDataPath build`), the tools are in
`build/SourcePackages/artifacts/sparkle/Sparkle/bin/`. They're also in the Sparkle 2.10.1 release
tarball.

```sh
SPARKLE_BIN=build/SourcePackages/artifacts/sparkle/Sparkle/bin
$SPARKLE_BIN/generate_keys                         # prints the PUBLIC key; the private key goes in your login keychain
$SPARKLE_BIN/generate_keys -x sparkle_private_key  # exports the PRIVATE key to a file for the secret
```

Back up the private key somewhere safe (a password manager), then delete the file. **Never generate
a new pair after the first release.** Installed copies trust only the public key they shipped with.

### 4. GitHub secrets and variables

Exact names, all on `nelitow/ultrabass9000` (Settings → Secrets and variables → Actions), or with
`gh`:

```sh
R=nelitow/ultrabass9000
# Secrets
base64 -i DeveloperID.p12      | gh secret set DEVELOPER_ID_P12_BASE64   -R $R
gh secret set DEVELOPER_ID_P12_PASSWORD -R $R          # prompts; paste the .p12 password
base64 -i AuthKey_XXXXXXXXXX.p8 | gh secret set NOTARY_API_KEY_P8_BASE64 -R $R
gh secret set NOTARY_API_KEY_ID    -R $R --body XXXXXXXXXX
gh secret set NOTARY_API_ISSUER_ID -R $R --body xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx
gh secret set SPARKLE_ED_PRIVATE_KEY -R $R < sparkle_private_key
# Variables (not secret; both end up visible in the shipped app anyway)
gh variable set APPLE_TEAM_ID         -R $R --body ABCDE12345
gh variable set SPARKLE_PUBLIC_ED_KEY -R $R --body '<public key from generate_keys>'
```

| Name | Kind | Contents |
|---|---|---|
| `DEVELOPER_ID_P12_BASE64` | secret | base64 of the exported `.p12` |
| `DEVELOPER_ID_P12_PASSWORD` | secret | the `.p12` export password |
| `NOTARY_API_KEY_P8_BASE64` | secret | base64 of `AuthKey_<KEYID>.p8` |
| `NOTARY_API_KEY_ID` | secret | the API key's Key ID |
| `NOTARY_API_ISSUER_ID` | secret | the Issuer ID |
| `SPARKLE_ED_PRIVATE_KEY` | secret | contents of the file `generate_keys -x` wrote |
| `APPLE_TEAM_ID` | variable | the 10-character team ID of the Developer ID certificate |
| `SPARKLE_PUBLIC_ED_KEY` | variable | the public key `generate_keys` printed |

### 5. Your own local builds

The old hard-coded team `YUU5HHCFJD` is gone from `project.yml`. Put the team of a signing identity
that's actually in your keychain in `Config/Local.xcconfig` (gitignored), then run
`xcodegen generate`. On this Mac that's `SZVDAUSYX2`, the `OU` of
"Apple Development: nelitojr55@gmail.com (869X4Q9956)". The value in parentheses is a person ID, not
the team. No certificate for `YUU5HHCFJD` is installed here.

```sh
echo 'DEVELOPMENT_TEAM = SZVDAUSYX2' > Config/Local.xcconfig    # or the paid team, once its cert is installed
```

Verified: with that file, a plain `xcodebuild -scheme UltraBass9000 -configuration Debug build`
(Xcode automatic signing) gives `** BUILD SUCCEEDED **`, signed `Authority=Apple Development:
nelitojr55@gmail.com (869X4Q9956)`, `TeamIdentifier=SZVDAUSYX2`, `flags=0x10000(runtime)`.

A copy whose bundle ID was already granted audio capture under a different certificate gets the
permission prompt again, because TCC ties a grant to the signing identity.

### 6. Rehearse, then check by hand once

1. **Actions → Release → Run workflow**, version `0.1.0`. It signs, notarizes and verifies, but
   doesn't publish. Download the artifact.
2. On a Mac: open the DMG, drag the app to Applications, launch it. Confirm the audio-recording
   prompt appears, allow it, start the engine, play something, and watch the meters move. Then run
   Auto-Sync and confirm it measures. This is the part no script could do (see above).

### 7. Tag the release

```sh
git checkout main && git pull
git tag v0.1.0
git push origin v0.1.0
```

The workflow publishes the release with `UltraBass9000-0.1.0.dmg`, `UltraBass9000-0.1.0.zip`,
`appcast.xml`, `ultrabass9000.rb` and `SHA256SUMS.txt`. The download button on the website appears
by itself. Later releases: tag `v0.1.1`, `v0.2.0`, and so on, on `main`, in order.

### 8. After the first release

- **Homebrew tap:** create `nelitow/homebrew-tap`, add the release's `ultrabass9000.rb` as
  `Casks/ultrabass9000.rb`, and push. Install with `brew install --cask nelitow/tap/ultrabass9000`.
  Repeat the copy for each release, or automate it later.
- **Search:** add `https://nelitow.github.io/ultrabass9000/` as a URL-prefix property in Google
  Search Console and Bing Webmaster Tools, and submit `sitemap.xml` in both.
  `robots.txt` isn't shipped: crawlers only read it at the host root (`nelitow.github.io/robots.txt`),
  which a project Pages site can't serve, and the default with no file is "crawl everything".
- **README:** optionally change "once the first one exists" to a direct link to the latest release.
