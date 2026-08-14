#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="$PROJECT_DIR/.build"
APP_DIR="$BUILD_DIR/DeepSeek Harness Native.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
RESOURCES_DIR="$APP_DIR/Contents/Resources"
SOURCE_GLOB="$PROJECT_DIR/Sources/DeepSeekHarnessDesktop"
SIGN_IDENTITY="${DEEPSEEK_HARNESS_SIGN_IDENTITY:--}"

if [[ "$APP_DIR" != "$PROJECT_DIR/.build/DeepSeek Harness Native.app" ]]; then
  echo "Unexpected build output path: $APP_DIR" >&2
  exit 1
fi

rm -rf "$APP_DIR"
mkdir -p "$BUILD_DIR" "$MACOS_DIR" "$RESOURCES_DIR"

swiftc -O -target arm64-apple-macos13.0 \
  -framework Cocoa -framework WebKit \
  "$SOURCE_GLOB"/*.swift \
  -o "$BUILD_DIR/DeepSeekHarnessNative-arm64"

swiftc -O -target x86_64-apple-macos13.0 \
  -framework Cocoa -framework WebKit \
  "$SOURCE_GLOB"/*.swift \
  -o "$BUILD_DIR/DeepSeekHarnessNative-x86_64"

lipo -create \
  "$BUILD_DIR/DeepSeekHarnessNative-arm64" \
  "$BUILD_DIR/DeepSeekHarnessNative-x86_64" \
  -output "$MACOS_DIR/DeepSeek Harness Native"

cp "$PROJECT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$PROJECT_DIR/Resources/DeepSeekHarness.icns" "$RESOURCES_DIR/DeepSeekHarness.icns"
chmod +x "$MACOS_DIR/DeepSeek Harness Native"

plutil -lint "$APP_DIR/Contents/Info.plist"
file "$MACOS_DIR/DeepSeek Harness Native"

if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --options runtime --sign - "$APP_DIR"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
fi
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "Built: $APP_DIR"
