#!/bin/bash
set -e
cd "$(dirname "$0")"

APP="Iris.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
mkdir -p "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
if [ -f Iris.icns ]; then
    cp Iris.icns "$APP/Contents/Resources/Iris.icns"
fi

echo "Building via SwiftPM (release, arm64)…"
swift build -c release --arch arm64 2>&1 | tail -20

BIN=".build/arm64-apple-macosx/release/iris"
if [ ! -f "$BIN" ]; then
    BIN=".build/release/iris"
fi

cp "$BIN" "$APP/Contents/MacOS/iris"
strip -x "$APP/Contents/MacOS/iris" 2>/dev/null || true
codesign --force --deep --sign - "$APP" 2>/dev/null || true

echo "Built $APP"
du -sh "$APP"
du -h "$APP/Contents/MacOS/iris"
