#!/bin/bash
# Makes build/GIF-Maker-<version>.dmg from build/GIF Maker.app
set -euo pipefail
cd "$(dirname "$0")/.."
V=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
STAGE=build/dmg
rm -rf "$STAGE"; mkdir -p "$STAGE"
cp -R "build/GIF Maker.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
cp "docs/How to install.txt" "$STAGE/" 2>/dev/null || true
OUT="build/GIF-Maker-$V.dmg"
rm -f "$OUT"
hdiutil create -volname "GIF Maker $V" -srcfolder "$STAGE" -ov -format UDZO "$OUT" >/dev/null
echo "Made $OUT"
