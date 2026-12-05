#!/bin/bash
#
# Lay out the disk image's window, once, and keep the result.
#
# Where the icons sit and what is drawn behind them is a file the Finder
# writes (.DS_Store) when somebody arranges a window. This arranges one by
# asking the Finder to, and saves what it wrote into Resources/dmg, where
# Scripts/make_dmg.sh copies it from. So a release needs no Finder, which a
# build machine may not let a script talk to.
#
# Run it again only when the layout changes, on a Mac with a screen, and commit
# Resources/dmg/DS_Store and background.tiff. The volume must be called "Forge":
# the layout finds its background by that name.
set -euo pipefail

cd "$(dirname "$0")/.."

OUT="Resources/dmg"
WORK="$(mktemp -d)"
VOLUME="Forge"
MOUNT="/Volumes/$VOLUME"
trap 'hdiutil detach "$MOUNT" -quiet 2>/dev/null || true' EXIT

[ -e "$MOUNT" ] && { echo "$MOUNT is already there. Eject it first." >&2; exit 1; }

echo "==> Drawing the background"
swift Scripts/dmg_background.swift "$WORK"
tiffutil -cathidpicheck "$WORK/background.png" "$WORK/background@2x.png" -out "$OUT/background.tiff" 2>/dev/null

echo "==> Making a disk to arrange"
STAGE="$WORK/stage"
mkdir -p "$STAGE/.background" "$STAGE/Forge.app"
cp "$OUT/background.tiff" "$STAGE/.background/background.tiff"
cp "$OUT/Open Me First.txt" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -fs HFS+ -format UDRW -ov "$WORK/layout.dmg" >/dev/null
hdiutil attach "$WORK/layout.dmg" -noautoopen >/dev/null

echo "==> Asking the Finder to arrange it"
# The numbers are the ones in dmg_background.swift: 480 by 600, Forge above
# Applications in one track, the note below them.
osascript <<APPLESCRIPT
with timeout of 30 seconds
  tell application "Finder"
    tell disk "$VOLUME"
      open
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      set the bounds of container window to {200, 100, 680, 728}
      set arrangement of icon view options of container window to not arranged
      set icon size of icon view options of container window to 80
      set text size of icon view options of container window to 12
      set background picture of icon view options of container window to file ".background:background.tiff"
      set position of item "Forge.app" of container window to {120, 150}
      set position of item "Applications" of container window to {120, 360}
      set position of item "Open Me First.txt" of container window to {120, 510}
      close
      open
      update without registering applications
      delay 2
      close
    end tell
  end tell
end timeout
APPLESCRIPT

sync
# The Finder writes the file a moment after the window closes.
for _ in 1 2 3 4 5 6 7 8 9 10; do [ -s "$MOUNT/.DS_Store" ] && break; sleep 1; done
[ -s "$MOUNT/.DS_Store" ] || { echo "The Finder wrote no layout." >&2; exit 1; }
cp "$MOUNT/.DS_Store" "$OUT/DS_Store"
echo "Wrote $OUT/DS_Store and $OUT/background.tiff"
