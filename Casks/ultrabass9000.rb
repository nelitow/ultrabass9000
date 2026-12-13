cask "ultrabass9000" do
  # The release workflow renders this file with the real version and checksum and attaches it to
  # each GitHub release as ultrabass9000.rb. Copy that asset into the tap; do not hand-edit these.
  version "0.0.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/nelitow/ultrabass9000/releases/download/v#{version}/UltraBass9000-#{version}.dmg"
  name "ULTRABASS:9000"
  desc "Send system audio to several outputs, each with its own EQ, filters and delay"
  homepage "https://nelitow.github.io/ultrabass9000/"

  livecheck do
    url :url
    strategy :github_latest
  end

  # Sparkle updates the app in place; Homebrew should not fight it.
  auto_updates true
  depends_on macos: ">= :tahoe"

  app "UltraBass9000.app"

  zap trash: [
    "~/Library/Caches/com.nelitojr.UltraBass9000",
    "~/Library/HTTPStorages/com.nelitojr.UltraBass9000",
    "~/Library/Preferences/com.nelitojr.UltraBass9000.plist",
    "~/Library/Saved Application State/com.nelitojr.UltraBass9000.savedState",
  ]
end
