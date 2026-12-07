#!/bin/zsh
# Builds a universal, ad-hoc signed Reclaim.app for a GitHub release and zips it.
# Release builds work on the whole photo library (TestSetGuard lifted, see Reclaim/build.sh).
# Output goes to ~/Library/Caches/Reclaim/dist, never into this repo (it lives in iCloud Drive).
set -euo pipefail
cd "$(dirname "$0")"
Reclaim/build.sh --universal --release
APP=~/Library/Caches/Reclaim/release/Reclaim.app
DIST=~/Library/Caches/Reclaim/dist
mkdir -p "$DIST" && rm -f "$DIST/Reclaim.zip"
# Zip without extended attributes: they'd unzip as ._ files and break the signature.
ditto -c -k --norsrc --noextattr --noacl --keepParent "$APP" "$DIST/Reclaim.zip"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Reclaim/Support/Info.plist)
codesign --verify --strict "$APP"
echo "Built $DIST/Reclaim.zip (version $VERSION)"
lipo -archs "$APP/Contents/MacOS/Reclaim"
shasum -a 256 "$DIST/Reclaim.zip"
