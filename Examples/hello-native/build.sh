#!/bin/sh
# Builds HelloWidget.bundle next to manifest.json.
#
# The bundle is compiled against Harbor's module interfaces but does not link
# HarborSDK/HarborCore object code: `-undefined dynamic_lookup` resolves those
# symbols from the running Harbor app (linked with -export_dynamic). That keeps
# one copy of every SDK type so Harbor's `as?` checks work.
#
# Usage: ./build.sh [path-to-harbor-repo] [debug|release]
set -eu
HERE="$(cd "$(dirname "$0")" && pwd)"
HARBOR="${1:-$HERE/../..}"
CONFIG="${2:-debug}"
NAME=HelloWidget

echo "Building Harbor SDK modules ($CONFIG)…"
(cd "$HARBOR" && swift build -c "$CONFIG" --product HarborSDK)
BIN="$(cd "$HARBOR" && swift build -c "$CONFIG" --show-bin-path)"

OUT="$HERE/$NAME.bundle/Contents"
rm -rf "$HERE/$NAME.bundle"
mkdir -p "$OUT/MacOS"

echo "Compiling $NAME…"
xcrun swiftc -emit-library -parse-as-library \
  -module-name "$NAME" \
  -target "$(uname -m)-apple-macos14.0" \
  -I "$BIN/Modules" -I "$BIN" \
  -Xlinker -undefined -Xlinker dynamic_lookup \
  "$HERE"/Sources/$NAME/*.swift \
  -o "$OUT/MacOS/$NAME"

cat > "$OUT/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>com.example.hello-native</string>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>NSPrincipalClass</key><string>HelloWidgetPrincipal</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$HERE/$NAME.bundle"
echo "Built $HERE/$NAME.bundle — copy this folder into ~/Library/Application Support/Harbor/Extensions"
