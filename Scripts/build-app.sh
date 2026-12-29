#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
swift build -c "$CONFIG"

BIN="$ROOT/.build/$CONFIG/AndroidPane"
if [[ ! -x "$BIN" ]]; then
  BIN="$ROOT/.build/$(uname -m)-apple-macosx/$CONFIG/AndroidPane"
fi
if [[ ! -x "$BIN" ]]; then
  echo "Could not find built AndroidPane binary" >&2
  exit 1
fi

APP="$ROOT/dist/AndroidPane.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AndroidPane"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
chmod +x "$APP/Contents/MacOS/AndroidPane"

ICONSET="$ROOT/dist/AppIcon.iconset"
rm -rf "$ICONSET"
swift "$ROOT/Scripts/make-icon.swift" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist" >/dev/null 2>&1 || \
  /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon" "$APP/Contents/Info.plist"

codesign --force --deep --sign - "$APP"
echo "Built $APP"
