# Releasing

ULTRABASS:9000 ships as a signed, notarized download built by `.github/workflows/release.yml`.
Pushing a version tag is the whole release process. The first-time setup (certificates, keys,
GitHub secrets) is in [READY.md](READY.md).

## Why it's signed or nothing

macOS grants audio-capture permission only to properly signed builds. An ad-hoc signed build (which
is all CI can produce without a paid Apple Developer account) launches, looks completely normal,
shows its meters, and captures nothing at all. The failure is silent and looks like a bug in the
app rather than a signing problem. Without notarization, Gatekeeper also refuses to open the app on
any other Mac and reports it as damaged.

So the release workflow **refuses to run** unless every credential is present
(`scripts/release/require-credentials.sh`). It never falls back to an unsigned build.

## Cutting a release

```sh
git checkout main && git pull
git tag v0.2.0          # must look like vMAJOR.MINOR.PATCH
git push origin v0.2.0
```

The workflow then:

1. Checks that every credential exists, and that no release with this tag exists yet.
2. Sets `MARKETING_VERSION` from the tag and `CURRENT_PROJECT_VERSION` to the commit count, which
   only goes up along `main`. Sparkle compares the latter, so tag releases on `main`, in order.
3. Builds an unsigned Release archive (`scripts/release/build.sh`) with the team ID and the Sparkle
   public key passed as build settings.
4. Imports the Developer ID certificate into a throwaway keychain (`import-certificate.sh`) and
   signs inside out with the hardened runtime and a secure timestamp (`sign.sh`): Sparkle's XPC
   services, `Autoupdate`, `Updater.app`, the framework, then the app with
   `UltraBass9000.entitlements`. It never uses `codesign --deep`.
5. Notarizes a `ditto` zip of the app with `xcrun notarytool submit --wait` and an App Store Connect
   API key, then staples the app (`notarize.sh`).
6. Packages the stapled app as `UltraBass9000-<version>.zip` (`ditto -c -k --keepParent`, for
   Sparkle) and `UltraBass9000-<version>.dmg` (for people and Homebrew), signs the DMG, and
   notarizes and staples the DMG too (`package.sh`, `notarize.sh`).
7. Turns Gatekeeper assessments on (hosted runners ship with them off) and verifies everything
   (`verify.sh --release`): `codesign --verify --deep --strict`, the hardened runtime, the Developer
   ID team, and the timestamp on every nested binary, the entitlements, the usage strings,
   `spctl` reporting `source=Notarized Developer ID` for the app and the DMG, `syspolicy_check
   distribution`, and stapled tickets on the app, the app inside the zip, and the DMG.
8. Signs the zip with Sparkle's EdDSA key (taken from the Sparkle package SwiftPM resolved, so the
   tool matches the framework), checks the signature against the public key baked into the app, and
   writes `appcast.xml` (`appcast.sh`).
9. Renders the Homebrew cask with the DMG's checksum (`cask.sh`) and writes `SHA256SUMS.txt`.
10. Publishes the GitHub release with the DMG, zip, `appcast.xml`, `ultrabass9000.rb` and
    `SHA256SUMS.txt`, using generated release notes.

If any step fails, nothing is published, and the signing keychain is deleted either way.

### Rehearsing without publishing

**Actions → Release → Run workflow**, with a version such as `0.2.0`, runs steps 1 to 9 for real
(signing, notarization, Gatekeeper) and attaches the files to the run as an artifact instead of
publishing them. Do this once after adding the credentials.

### Rehearsing on a laptop

The same scripts run locally with any signing identity. They can't notarize without the API key,
and `verify.sh` without `--release` skips the Developer ID, notarization, and Gatekeeper checks:

```sh
scripts/release/build.sh 0.2.0 1
scripts/release/sign.sh dist/UltraBass9000.app "Apple Development"   # or a SHA-1 from security find-identity
scripts/release/package.sh dist/UltraBass9000.app 0.2.0 "Apple Development"
scripts/release/verify.sh dist/UltraBass9000.app dist/UltraBass9000-0.2.0.zip dist/UltraBass9000-0.2.0.dmg
```

## Updates (Sparkle 2)

- The app's `SUFeedURL` is `https://github.com/nelitow/ultrabass9000/releases/latest/download/appcast.xml`,
  which always serves the appcast of the newest published (non-draft, non-prerelease) release. So
  publishing a release is what offers the update, and nothing has to be committed to `main`.
- `SUPublicEDKey` comes from the `SPARKLE_PUBLIC_ED_KEY` build setting. Local and CI builds leave it
  empty, so they never start the updater and **Check for Updates…** stays disabled.
- The private key exists only in the `SPARKLE_ED_PRIVATE_KEY` secret (and the owner's backup). It's
  piped to `sign_update` on stdin and never written to disk on the runner.
- **Never rotate the key casually.** Every installed copy trusts only the public key it shipped with.
  A release signed with a different key is rejected by all of them, silently.

## Homebrew

Each release has an `ultrabass9000.rb` asset: `Casks/ultrabass9000.rb` with the version and
SHA-256 filled in. To publish it, copy it into the tap repository (`nelitow/homebrew-tap`, which
doesn't exist yet) as `Casks/ultrabass9000.rb` and push. Users then install it with:

```sh
brew install --cask nelitow/tap/ultrabass9000
```

The cask declares `auto_updates true`, so Homebrew leaves updates to Sparkle, and
`depends_on macos: :tahoe` (macOS 26 or later).

## Continuous integration

`.github/workflows/ci.yml` builds and tests on every push and pull request with signing disabled,
then runs the release scripts end to end with an ad-hoc signature so they can't rot between
releases. It also checks that the credential gate refuses an empty environment. Nothing from CI is
published.

Both workflows pin `runs-on: macos-26` because the project targets macOS 26.0 and needs a matching
SDK. They fail with an explicit message if the runner image stops providing one.
