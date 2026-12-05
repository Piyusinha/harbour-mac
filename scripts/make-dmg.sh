#!/usr/bin/env bash
# Builds a universal (Apple silicon + Intel), Developer ID–signed Harbor.app and
# a styled, signed installer DMG: dist/Harbor-<version>.dmg.
#
# Usage:
#   SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" scripts/make-dmg.sh
#   NOTARY_PROFILE=harbor-notary SIGN_IDENTITY="…" scripts/make-dmg.sh   # + notarize and staple
#
# Notarization needs a stored notarytool profile, created once with:
#   xcrun notarytool store-credentials harbor-notary --apple-id you@example.com --team-id TEAMID
# (it asks for an app-specific password from appleid.apple.com).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
: "${SIGN_IDENTITY:?Set SIGN_IDENTITY to your \"Developer ID Application: …\" identity}"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Sources/HarborApp/Info.plist)"
APP="$ROOT/dist/Harbor.app"
FINAL="$ROOT/dist/Harbor-$VERSION.dmg"
RW="$ROOT/dist/Harbor-rw.dmg"
VOLUME="Harbor"

echo "▸ Building Harbor $VERSION (universal, $SIGN_IDENTITY)"
UNIVERSAL=1 SIGN_IDENTITY="$SIGN_IDENTITY" scripts/build-app.sh

echo "▸ Staging the disk image"
STAGE="$(mktemp -d)/dmg"
mkdir -p "$STAGE/.background"
cp -R "$APP" "$STAGE/Harbor.app"
ln -s /Applications "$STAGE/Applications"
cp Resources/dmg/background.tiff "$STAGE/.background/background.tiff"
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"

rm -f "$RW" "$FINAL"
hdiutil create -volname "$VOLUME" -srcfolder "$STAGE" -ov -format UDRW -fs HFS+ "$RW" >/dev/null
# Unmount a leftover volume with the same name first.
[ -d "/Volumes/$VOLUME" ] && hdiutil detach "/Volumes/$VOLUME" -force >/dev/null 2>&1 || true
MOUNT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | grep -o '/Volumes/.*$' | head -1)"
echo "▸ Laying out $MOUNT"
# Custom volume icon.
if command -v SetFile >/dev/null 2>&1; then SetFile -a C "$MOUNT"; fi

# Finder window: 600 × 400 content, icons at the arrow's ends, no toolbar.
osascript <<EOF
tell application "Finder"
    tell disk "$VOLUME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set the bounds of container window to {200, 120, 800, 548}
        set opts to the icon view options of container window
        set arrangement of opts to not arranged
        set icon size of opts to 112
        set text size of opts to 13
        set background picture of opts to file ".background:background.tiff"
        set position of item "Harbor.app" of container window to {150, 190}
        set position of item "Applications" of container window to {450, 190}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
chmod -Rf go-w "$MOUNT" || true
sync
hdiutil detach "$MOUNT" >/dev/null

echo "▸ Compressing"
hdiutil convert "$RW" -format UDZO -imagekey zlib-level=9 -o "$FINAL" >/dev/null
rm -f "$RW"

echo "▸ Signing the disk image"
codesign --sign "$SIGN_IDENTITY" --timestamp "$FINAL"
codesign --verify --verbose=1 "$FINAL"

if [ -n "${NOTARY_PROFILE:-}" ]; then
  echo "▸ Notarizing (this takes a few minutes)"
  xcrun notarytool submit "$FINAL" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$FINAL"
  spctl --assess --type open --context context:primary-signature --verbose "$FINAL" || true
else
  echo "  Not notarized (set NOTARY_PROFILE to notarize): downloads will need right-click → Open the first time."
fi

shasum -a 256 "$FINAL"
echo "✓ $FINAL"
