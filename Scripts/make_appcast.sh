#!/bin/bash
#
# Write build/appcast.xml: the feed an installed Forge reads to learn that
# there is a newer one. It has one item, this version, and points at the disk
# image attached to this version's release on GitHub.
#
# The disk image is signed here with Sparkle's key, and an installed Forge
# takes no update that the SUPublicEDKey in its Info.plist does not vouch for.
# The private key is read from SPARKLE_ED_PRIVATE_KEY, which is the release
# workflow's secret; with that unset it is the one in the login Keychain,
# where Sparkle's generate_keys left it under the account "forge". It is
# never written anywhere.
#
#   Scripts/make_appcast.sh [disk image] [the app's Info.plist] [feed to write]
#
# Paths are from the top of the repository, or whole.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="$(./Scripts/version.sh)"
DMG="${1:-build/Forge-$VERSION.dmg}"
INFO="${2:-build/Forge.app/Contents/Info.plist}"
FEED="${3:-build/appcast.xml}"
REPOSITORY="${GITHUB_REPOSITORY:-thousandflowers/Forge}"
SIGN=".build/artifacts/sparkle/Sparkle/bin/sign_update"

[ -f "$DMG" ] || { echo "No $DMG. Run Scripts/make_dmg.sh first." >&2; exit 1; }
[ -f "$INFO" ] || { echo "No $INFO. Run Scripts/build_app.sh first." >&2; exit 1; }
[ -x "$SIGN" ] || { echo "No $SIGN. Run swift package resolve first." >&2; exit 1; }

read_info() { /usr/libexec/PlistBuddy -c "Print :$1" "$INFO"; }

# Sparkle compares the feed's version with the CFBundleVersion of the app
# that is running: a feed that says another number than the app in the disk
# image would offer the same update again after it was installed.
BUILT="$(read_info CFBundleVersion)"
[ "$BUILT" = "$VERSION" ] || { echo "The app in $INFO is $BUILT, and this feed would say $VERSION." >&2; exit 1; }
MINIMUM_SYSTEM="$(read_info LSMinimumSystemVersion)"
PUBLIC_KEY="$(read_info SUPublicEDKey)"

echo "==> Signing $DMG"
if [ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]; then
  # On standard input: an argument can be read by anything that lists processes.
  SIGNATURE="$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$SIGN" --ed-key-file - -p "$DMG")"
else
  SIGNATURE="$("$SIGN" --account forge -p "$DMG")"
fi

# A feed signed with any other key is one that every installed Forge refuses,
# and nobody would know until somebody said that updating does not work.
swift Scripts/verify_update.swift "$DMG" "$SIGNATURE" "$PUBLIC_KEY" \
  || { echo "The key that signed $DMG is not the one SUPublicEDKey names in $INFO: no installed Forge would take this update." >&2; exit 1; }

echo "==> Writing $FEED"
mkdir -p "$(dirname "$FEED")"
cat > "$FEED" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Forge</title>
    <link>https://github.com/$REPOSITORY/releases</link>
    <item>
      <title>Forge $VERSION</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$VERSION</sparkle:version>
      <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$MINIMUM_SYSTEM</sparkle:minimumSystemVersion>
      <enclosure
        url="https://github.com/$REPOSITORY/releases/download/v$VERSION/$(basename "$DMG")"
        length="$(stat -f%z "$DMG")"
        type="application/octet-stream"
        sparkle:edSignature="$SIGNATURE"/>
    </item>
  </channel>
</rss>
XML

xmllint --noout "$FEED"
echo "Built $FEED"
