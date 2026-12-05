#!/bin/bash
#
# Package build/Forge.app into a DMG, using only tools macOS already ships.
#
# What somebody sees on opening it - Forge and Applications in one track, the
# three steps, a file called "Open Me First" - is laid out by Resources/dmg/DS_Store, which
# Scripts/dmg_layout.sh made once by asking the Finder. The volume is called
# "Forge" and nothing else: the layout finds its background by that name.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="$(./Scripts/version.sh)"
APP="build/Forge.app"
DMG="build/Forge-$VERSION.dmg"
STAGE="build/dmg"
LOOKS="Resources/dmg"

[ -d "$APP" ] || { echo "No $APP. Run Scripts/build_app.sh first." >&2; exit 1; }

echo "==> Staging"
rm -rf "$STAGE" "$DMG"
mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "$LOOKS/Open Me First.txt" "$STAGE/"
cp "$LOOKS/background.tiff" "$STAGE/.background/background.tiff"
cp "$LOOKS/DS_Store" "$STAGE/.DS_Store"

echo "==> Creating $DMG"
hdiutil create \
  -volname "Forge" \
  -srcfolder "$STAGE" \
  -fs HFS+ \
  -ov -format UDZO \
  "$DMG" >/dev/null

rm -rf "$STAGE"

# Signed when there is an identity to sign with, so the notary has something
# to vouch for; left as it is otherwise.
if [ -n "${CODESIGN_IDENTITY:-}" ] && [ "$CODESIGN_IDENTITY" != "-" ]; then
  echo "==> Signing the disk image"
  codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$DMG"
fi

shasum -a 256 "$DMG"
echo "Built $DMG"
