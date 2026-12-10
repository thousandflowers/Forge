#!/bin/bash
#
# Build Forge.app.
#
# SwiftPM produces a bare executable, and macOS treats a bare executable with no
# Info.plist as a background agent: it runs, it even creates its window, but
# nothing ever appears on screen. The app bundle is what makes Forge a visible
# app, so this script is the only supported way to build something runnable.
set -euo pipefail

cd "$(dirname "$0")/.."

VERSION="$(./Scripts/version.sh)"
APP="build/Forge.app"
CONTENTS="$APP/Contents"

# What Shortcuts lists is not found by looking at the app: it is read from a
# folder in it, Metadata.appintents, which Xcode writes and SwiftPM does not.
# Without it the Convert Files action was in the code and nowhere else. Two
# things make it here: the compiler is asked to write down the constants of
# everything that is an intent (the protocols it looks for are Xcode's own
# list), and Apple's processor turns those into the folder, further down.
INTENT_FLAGS=(
  -Xswiftc -emit-const-values
  -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file
  -Xswiftc -Xfrontend -Xswiftc "$PWD/Resources/intents/protocols.json"
)

echo "==> Building Forge $VERSION (arm64 + x86_64)"
swift build -c release --arch arm64 --arch x86_64 "${INTENT_FLAGS[@]}"
# Asked, not assumed: the universal build moved from .build/apple to .build/out
# between toolchains, and copying from the old path shipped a stale binary
# left there by an earlier build without a word.
BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"

cp "$BIN_DIR/Forge" "$CONTENTS/MacOS/Forge"

# Sparkle, which brings a newer Forge to this one, is a framework the app has
# to carry. Taken from the package as it was downloaded, both architectures
# and its helpers with it, and the links inside it kept as links.
SPARKLE=".build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
[ -d "$SPARKLE" ] || { echo "No $SPARKLE: the app would not start without it." >&2; exit 1; }
mkdir -p "$CONTENTS/Frameworks"
cp -R "$SPARKLE" "$CONTENTS/Frameworks/"
# SwiftPM tells the binary to look for it beside itself, where the build left
# it. In the app it is in Frameworks. Said from where the binary really is,
# so the `forge` command, which is a link to it, finds the framework too.
install_name_tool -add_rpath "@loader_path/../Frameworks" "$CONTENTS/MacOS/Forge"

# No `forge` symlink beside the executable: the default macOS filesystem is
# case-insensitive, so `forge` and `Forge` are the same name and the link would
# point at itself. The tool is installed outside the bundle instead.

if [ -f Resources/Forge.icns ]; then
  cp Resources/Forge.icns "$CONTENTS/Resources/Forge.icns"
  ICON_ENTRY='<key>CFBundleIconFile</key><string>Forge</string>'
else
  echo "    no Resources/Forge.icns; the app will use the generic icon"
  ICON_ENTRY=''
fi

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Forge</string>
  <key>CFBundleIdentifier</key><string>com.eugeniozamengo.Forge</string>
  <key>CFBundleName</key><string>Forge</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <!-- Where a newer Forge is looked for, and the public half of the key its
       disk image has to be signed with. Scripts/make_appcast.sh writes the
       feed and the release workflow attaches it. -->
  <key>SUFeedURL</key><string>https://github.com/thousandflowers/Forge/releases/latest/download/appcast.xml</string>
  <key>SUPublicEDKey</key><string>y5AoHu2x99w3LoCeIxYjz95pbzulK2axalXjOEwbNAk=</string>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <!-- Any file or folder, because what Forge can read is asked of the
           frameworks at run time rather than listed here. Alternate, so Forge
           is offered in Open With and takes drops on its Dock icon, and is
           never made the default app for anything. -->
      <key>CFBundleTypeName</key><string>Anything to convert</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>Alternate</string>
      <key>LSItemContentTypes</key><array><string>public.item</string></array>
    </dict>
  </array>
  <key>NSServices</key>
  <array>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Convert with Forge</string></dict>
      <key>NSMessage</key><string>convertFiles</string>
      <key>NSPortName</key><string>Forge</string>
      <key>NSSendFileTypes</key><array><string>public.item</string></array>
    </dict>
    <dict>
      <key>NSMenuItem</key><dict><key>default</key><string>Cut with Forge…</string></dict>
      <key>NSMessage</key><string>cutFile</string>
      <key>NSPortName</key><string>Forge</string>
      <key>NSSendFileTypes</key>
      <array><string>public.movie</string><string>public.audio</string><string>public.image</string></array>
    </dict>
  </array>
  <key>NSAppleEventsUsageDescription</key>
  <string>Forge asks the Finder which file is selected, to do a word from its list to that file. Nothing else is asked of the Finder.</string>
  <key>NSSpeechRecognitionUsageDescription</key>
  <string>Forge uses speech recognition on this Mac to turn recordings into text. Nothing is uploaded.</string>
  <!-- What macOS shows when it asks about a folder. Without these it asks
       all the same, and says only that Forge "would like to access files". -->
  <key>NSDesktopFolderUsageDescription</key>
  <string>Forge reads the files you ask it to convert on your Desktop, and writes the converted ones there. Nothing leaves your Mac.</string>
  <key>NSDocumentsFolderUsageDescription</key>
  <string>Forge reads the files you ask it to convert in Documents, and writes the converted ones there. Nothing leaves your Mac.</string>
  <key>NSDownloadsFolderUsageDescription</key>
  <string>Forge reads the files you ask it to convert in Downloads, and writes the converted ones there. Nothing leaves your Mac.</string>
  <key>NSRemovableVolumesUsageDescription</key>
  <string>Forge reads the files you ask it to convert on a disk you plugged in, and writes the converted ones where you say.</string>
  <key>NSNetworkVolumesUsageDescription</key>
  <string>Forge reads the files you ask it to convert on a network disk, and writes the converted ones where you say.</string>
  $ICON_ENTRY
</dict>
</plist>
PLIST

echo "==> Describing the Shortcuts action"
WORK="$(mktemp -d)"
# Beside the objects of the build just made, not of a debug build or the tests
# that share the folder: .build/out/Products/Release -> .build/out.
find "$(dirname "$(dirname "$BIN_DIR")")" -name '*.swiftconstvalues' -path '*/Forge.build/Release/*' -path '*arm64*' > "$WORK/constvals.list"
find "$PWD/Sources/Forge" -name '*.swift' > "$WORK/sources.list"
[ -s "$WORK/constvals.list" ] || { echo "The compiler wrote no constants: Shortcuts would not list the action." >&2; exit 1; }
xcrun appintentsmetadataprocessor \
  --output "$CONTENTS/Resources" \
  --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swiftc)")")")" \
  --module-name Forge \
  --sdk-root "$(xcrun --show-sdk-path)" \
  --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
  --platform-family macOS \
  --deployment-target 13.0 \
  --target-triple arm64-apple-macos13.0 \
  --source-file-list "$WORK/sources.list" \
  --swift-const-vals-list "$WORK/constvals.list" \
  --force --no-app-shortcuts-localization 2>/dev/null
grep -q ConvertFilesIntent "$CONTENTS/Resources/Metadata.appintents/extract.actionsdata" \
  || { echo "Metadata.appintents does not name the Convert Files action." >&2; exit 1; }

echo "==> Signing"
# Ad-hoc unless a real identity is provided, so the bundle is at least sealed.
# With a Developer ID it is signed the way the notary asks: hardened runtime
# and a timestamp. It loads no code of anybody else's, and the tools it runs
# are processes of their own. The one entitlement is for asking the Finder
# which file is selected: under the hardened runtime that is refused without it.
if [ -n "${CODESIGN_IDENTITY:-}" ] && [ "$CODESIGN_IDENTITY" != "-" ]; then
  ENTITLEMENTS="build/Forge.entitlements"
  cat > "$ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.automation.apple-events</key>
  <true/>
</dict>
</plist>
PLIST
  codesign --force --deep --options runtime --timestamp --entitlements "$ENTITLEMENTS" --sign "$CODESIGN_IDENTITY" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi

echo "==> Verifying"
lipo -archs "$CONTENTS/MacOS/Forge"
codesign --verify --deep --strict --verbose=1 "$APP"
# Started the way the `forge` command starts it, through a link from
# somewhere else: a binary that cannot find Sparkle dies here, not on
# somebody's Mac. With a home of its own, so it reads nothing of anybody's.
ln -s "$PWD/$CONTENTS/MacOS/Forge" "$WORK/forge"
CFFIXED_USER_HOME="$WORK" "$WORK/forge" --version
echo "Built $APP"
echo
echo "To install the command-line tool:"
echo "  ln -s \"$PWD/$CONTENTS/MacOS/Forge\" /usr/local/bin/forge"
