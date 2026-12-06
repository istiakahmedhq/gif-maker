#!/bin/bash
# Builds "GIF Maker.app" (Apple Silicon + Intel) into build/.
#   scripts/build-app.sh            -> build only
#   scripts/build-app.sh --install  -> build and copy to /Applications
set -euo pipefail
cd "$(dirname "$0")/.."
APP="build/GIF Maker.app"
MIN=14.0
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

for ARCH in arm64 x86_64; do
  swiftc -swift-version 5 -O -parse-as-library -target $ARCH-apple-macos$MIN \
    Source/*.swift -o build/obj/GIFMaker-$ARCH
done
lipo -create build/obj/GIFMaker-arm64 build/obj/GIFMaker-x86_64 -output "$APP/Contents/MacOS/GIF Maker"

cp Resources/AppIcon.icns Resources/Info.plist "$APP/Contents/Resources/"
mv "$APP/Contents/Resources/Info.plist" "$APP/Contents/Info.plist"

# Bundle FFmpeg if it was built (scripts/build-ffmpeg.sh)
if [ -x vendor/ffmpeg/bin/ffmpeg ] && [ -x vendor/ffmpeg/bin/ffprobe ]; then
  cp vendor/ffmpeg/bin/ffmpeg vendor/ffmpeg/bin/ffprobe "$APP/Contents/Resources/"
  cp -R vendor/ffmpeg/licenses "$APP/Contents/Resources/FFmpeg Licenses" 2>/dev/null || true
  echo "FFmpeg bundled inside the app."
else
  echo "Note: no bundled FFmpeg (run scripts/build-ffmpeg.sh). The app will use Homebrew's FFmpeg."
fi

for B in "$APP/Contents/Resources/ffmpeg" "$APP/Contents/Resources/ffprobe"; do
  [ -f "$B" ] && codesign --force -s - "$B"
done
codesign --force -s - "$APP"
echo "Built $APP (version $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist))"

if [ "${1:-}" = "--install" ]; then
  rm -rf "/Applications/GIF Maker.app"
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/GIF Maker.app"
fi
