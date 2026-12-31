#!/bin/sh
# Builds build/EzTranslate.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product EzTranslate
app=build/EzTranslate.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp "$(swift build -c release --show-bin-path)/EzTranslate" "$app/Contents/MacOS/"

# A stable certificate keeps the Screen Recording permission across rebuilds.
# Without it, fall back to ad-hoc signing ("-"), which loses it every time.
identity="EzTranslate Local Signing"
security find-certificate -c "$identity" >/dev/null 2>&1 || identity=-
codesign --force --sign "$identity" "$app"
echo "Built $app"
