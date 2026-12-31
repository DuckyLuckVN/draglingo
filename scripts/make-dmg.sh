#!/bin/sh
# Builds the app and packs it into build/DragLingo-<version>.dmg
set -eu
cd "$(dirname "$0")/.."
./scripts/build-app.sh
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
dmg="build/DragLingo-$version.dmg"
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
cp -R build/DragLingo.app "$folder/"
cp Resources/dmg/*.txt "$folder/"
ln -s /Applications "$folder/Applications"
# Window size and icon positions, saved once from Finder.
[ ! -f Resources/dmg/DS_Store ] || cp Resources/dmg/DS_Store "$folder/.DS_Store"
hdiutil create -quiet -ov -volname DragLingo -srcfolder "$folder" -format UDZO "$dmg"
echo "Built $dmg"
