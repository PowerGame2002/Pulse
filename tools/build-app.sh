#!/bin/bash
# Builds Pulse.app (universal: Apple silicon + Intel), ad-hoc signed.
# Usage: tools/build-app.sh [version]     Output: build/Pulse.app
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="${1:-0.1.0}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
APP="build/Pulse.app"

echo "▸ Building release binary (arm64 + x86_64)"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Pulse"

echo "▸ Drawing the icon"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
swift tools/make-icon.swift "$ICONSET" >/dev/null
iconutil -c icns "$ICONSET" -o build/AppIcon.icns

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Pulse"
cp "$(dirname "$BIN")/PulseFanHelper" "$APP/Contents/MacOS/PulseFanHelper"
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo "▸ Signing (ad-hoc)"
codesign --force --deep --sign - --timestamp=none "$APP"
codesign --verify --deep --strict "$APP"

echo "✓ $APP ($VERSION, build $BUILD_NUMBER)"
lipo -info "$APP/Contents/MacOS/Pulse"
