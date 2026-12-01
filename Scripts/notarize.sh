#!/bin/bash
#
# Have Apple notarize the disk image, and staple the answer to it.
#
# Not switched on. It does nothing until there is a Developer ID to sign with:
# with CODESIGN_IDENTITY unset it says so and stops, which is what every
# release does today. docs/NOTARIZATION.md says what to set, here and on
# GitHub, when there is one.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="$(./Scripts/version.sh)"
DMG="build/Forge-$VERSION.dmg"

if [ -z "${CODESIGN_IDENTITY:-}" ] || [ "$CODESIGN_IDENTITY" = "-" ]; then
  echo "No Developer ID (CODESIGN_IDENTITY is not set): $DMG is not notarized."
  exit 0
fi

[ -f "$DMG" ] || { echo "No $DMG. Run Scripts/make_dmg.sh first." >&2; exit 1; }
for wanted in NOTARY_APPLE_ID NOTARY_TEAM_ID NOTARY_PASSWORD; do
  [ -n "${!wanted:-}" ] || { echo "$wanted is not set. See docs/NOTARIZATION.md." >&2; exit 1; }
done

echo "==> Sending $DMG to the notary"
xcrun notarytool submit "$DMG" \
  --apple-id "$NOTARY_APPLE_ID" \
  --team-id "$NOTARY_TEAM_ID" \
  --password "$NOTARY_PASSWORD" \
  --wait

echo "==> Stapling"
xcrun stapler staple "$DMG"
xcrun stapler validate "$DMG"

echo "==> Asking Gatekeeper"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
shasum -a 256 "$DMG"
