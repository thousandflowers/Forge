# Homebrew cask for Forge.
#
# A cask rather than a formula: Forge ships an app bundle, not a bare
# executable. The command-line tool is the same binary under another name, so
# it is linked rather than installed separately.
#
# To publish, copy this into a tap repository (Casks/forge.rb). `sha256` is
# the checksum of the disk image that is attached to the release, which
# `Scripts/make_dmg.sh` prints when it makes one: a disk image built again,
# on a build machine or here, has a different checksum, and this has to say
# the one people will download.
cask "forge" do
  version "0.3.2"
  sha256 "84e00a944b829ee3cb6cf14ae7bf6f3db1597a8219a1b2fde01ada24ddab3d85"

  url "https://github.com/thousandflowers/Forge/releases/download/v#{version}/Forge-#{version}.dmg"
  name "Forge"
  desc "File converter that works from a file's name"
  homepage "https://github.com/thousandflowers/Forge"

  depends_on macos: :ventura

  # Forge brings its own updates (Sparkle), so `brew upgrade` leaves it be.
  auto_updates true

  # The tool and the app are one binary, which decides from argv which to be.
  app "Forge.app"
  binary "#{appdir}/Forge.app/Contents/MacOS/Forge", target: "forge"

  zap trash: "~/Library/Application Support/Forge"

  # The build is ad-hoc signed until there is a Developer ID, so Gatekeeper
  # stops it: the app with a warning, and the `forge` command without a word
  # (it is killed, and exits 137).
  caveats do
    <<~EOS
      Forge is not yet notarized, so macOS stops it until you say otherwise,
      the app and the `forge` command alike. The quickest way is:
        xattr -dr com.apple.quarantine /Applications/Forge.app

      Or, for the app only: on macOS 15 or later open it, close the warning,
      then press Open Anyway in System Settings, Privacy & Security; on
      macOS 13 and 14 right-click it in Applications and choose Open.
    EOS
  end
end
