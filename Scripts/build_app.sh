#!/bin/zsh
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Beacon"
SCRATCH_DIR="${TMPDIR:-/tmp}/beacon-swiftpm-build"
BUILD_DIR="$SCRATCH_DIR/release"

if [[ "${1:-}" == "--install" ]]; then
  APP_BUNDLE="/Applications/$APP_NAME.app"
else
  APP_BUNDLE="$PROJECT_DIR/$APP_NAME.app"
fi

echo "==> Building $APP_NAME (Release)..."
cd "$PROJECT_DIR"
swift build -c release --scratch-path "$SCRATCH_DIR"

echo "==> Packaging $APP_BUNDLE (in-place to preserve inode & avoid duplicate Spotlight entries)..."
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp -f "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp -f "$PROJECT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

# Generate AppIcon.icns
TMP_ICONSET="$(mktemp -d)/AppIcon.iconset"
swift "$PROJECT_DIR/Scripts/generate_icon.swift" "$TMP_ICONSET"
iconutil -c icns "$TMP_ICONSET" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$TMP_ICONSET")"

# Ad-hoc code sign so macOS runs cleanly without warnings
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "==> Built successfully: $APP_BUNDLE"
