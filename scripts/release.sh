#!/bin/bash
# Publishes a new version to GitHub so everyone gets the update.
#   scripts/release.sh 1.2 "What changed in this version"
set -euo pipefail
cd "$(dirname "$0")/.."
V="${1:?Give a version, like: scripts/release.sh 1.2 \"Fixed a bug\"}"
NOTES="${2:-Version $V}"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $V" -c "Set :CFBundleVersion $V" Resources/Info.plist
scripts/build-app.sh --install
scripts/make-dmg.sh
git add -A
git commit -m "Version $V" || true
git tag "v$V"
git push origin HEAD --tags
gh release create "v$V" "build/GIF-Maker-$V.dmg" --title "GIF Maker $V" --notes "$NOTES"
echo "Released $V. Everyone will be told about it next time they open GIF Maker."
