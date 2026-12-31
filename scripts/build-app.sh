#!/bin/sh
# Builds build/DragLingo.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product DragLingo
app=build/DragLingo.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns Resources/MenuBarIcon*.png "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$(swift build -c release --show-bin-path)/DragLingo" "$app/Contents/MacOS/"
# Debug info holds the paths, and so the user name, of the Mac that built it.
strip -S "$app/Contents/MacOS/DragLingo"

# A stable certificate keeps the Screen Recording permission across rebuilds.
# Without it, fall back to ad-hoc signing ("-"), which loses it every time.
identity="EzTranslate Local Signing"
security find-certificate -c "$identity" >/dev/null 2>&1 || identity=-
codesign --force --sign "$identity" "$app"
echo "Built $app"
