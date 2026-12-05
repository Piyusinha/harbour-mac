#!/usr/bin/env bash
# Builds Harbor with SwiftPM and assembles a runnable, ad-hoc signed Harbor.app.
#
# Usage:
#   scripts/build-app.sh                 # release build → dist/Harbor.app
#   CONFIG=debug scripts/build-app.sh    # debug build
#   UNIVERSAL=1 scripts/build-app.sh     # arm64 + x86_64 (needs full Xcode)
#   SIGN_IDENTITY="Developer ID Application: …" scripts/build-app.sh
#   OPEN=1 scripts/build-app.sh          # launch when done
#   INSTALL=1 OPEN=1 scripts/build-app.sh # install to /Applications and launch it
#
# Requires macOS 14+ and Xcode 26 (Swift 6.2) for Liquid Glass; older Xcode
# builds too, with the material fallback.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIG="${CONFIG:-release}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
DIST="$ROOT/dist"
APP="$DIST/Harbor.app"

cd "$ROOT"
ARCH_FLAGS=()
if [ "${UNIVERSAL:-0}" = "1" ]; then ARCH_FLAGS=(--arch arm64 --arch x86_64); fi

echo "▸ Building ($CONFIG)…"
swift build -c "$CONFIG" --product Harbor ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"}
BIN_DIR="$(swift build -c "$CONFIG" --product Harbor ${ARCH_FLAGS[@]+"${ARCH_FLAGS[@]}"} --show-bin-path)"

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/Harbor" "$APP/Contents/MacOS/Harbor"
cp "$ROOT/Sources/HarborApp/Info.plist" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# SwiftPM resource bundles (if any target declares resources).
shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do cp -R "$bundle" "$APP/Contents/Resources/"; done
shopt -u nullglob

# Sample extensions shown in Settings → Extensions → Examples.
if [ -d "$ROOT/Examples" ]; then cp -R "$ROOT/Examples" "$APP/Contents/Resources/Examples"; fi

# App icon, if one has been added.
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" 2>/dev/null || true
fi

echo "▸ Signing (${SIGN_IDENTITY})"
# Developer ID builds (for distribution) need Apple's secure timestamp to notarize.
TIMESTAMP="--timestamp=none"
case "$SIGN_IDENTITY" in "Developer ID"*) TIMESTAMP="--timestamp" ;; esac
codesign --force --options runtime "$TIMESTAMP" \
  --entitlements "$ROOT/Sources/HarborApp/Harbor.entitlements" \
  --sign "$SIGN_IDENTITY" "$APP"
codesign --verify --verbose=1 "$APP"

echo "✓ Built $APP"
echo "  Note: ad-hoc signatures change every build, so macOS may ask again for"
echo "  Accessibility and Screen Recording. Use a stable SIGN_IDENTITY to avoid that."
# INSTALL=1: copy to /Applications (where "Open Harbor at login" expects it) and use that copy.
if [ "${INSTALL:-0}" = "1" ]; then
  pkill -TERM -x Harbor 2>/dev/null && sleep 1 || true
  rm -rf "/Applications/Harbor.app"
  cp -R "$APP" "/Applications/Harbor.app"
  echo "✓ Installed /Applications/Harbor.app"
  APP="/Applications/Harbor.app"
fi
if [ "${OPEN:-0}" = "1" ]; then open "$APP"; fi
