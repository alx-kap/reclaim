#!/bin/zsh
# Builds Reclaim.app (dev build) into ~/Library/Caches/Reclaim/build.
#   --universal  Apple silicon + Intel.
#   --release    Public release build (used by ../release.sh): compiled with RECLAIM_RELEASE,
#                which lifts TestSetGuard so Reclaim works on the whole library, into
#                ~/Library/Caches/Reclaim/release. Ad-hoc signed unless RECLAIM_SIGN_ID is set
#                (the author's own copy: keeps permissions across rebuilds). Dev builds never set it.
#
# Signing: macOS privacy permissions (Photos, Contacts) are tied to the
# app's code signature. An ad-hoc signature changes on every build, so macOS forgets those
# permissions after each rebuild. If a code-signing identity named "Reclaim Dev" exists in
# your keychain (see docs/DEVELOPMENT.md), it is used instead and permissions persist.
# Override with RECLAIM_SIGN_ID="<identity>".
set -euo pipefail
cd "$(dirname "$0")"

# Build outside iCloud Drive: its extended attributes make codesign fail,
# and build products shouldn't sync (or count against iCloud storage).
UNIVERSAL=0 RELEASE=0
for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --release) RELEASE=1 ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
if (( RELEASE )); then
  SCRATCH=~/Library/Caches/Reclaim/swiftpm-release
  APP=~/Library/Caches/Reclaim/release/Reclaim.app
else
  SCRATCH=~/Library/Caches/Reclaim/swiftpm
  APP=~/Library/Caches/Reclaim/build/Reclaim.app
fi
FLAGS=(-c release --scratch-path "$SCRATCH")
(( UNIVERSAL )) && FLAGS+=(--arch arm64 --arch x86_64)
(( RELEASE )) && FLAGS+=(-Xswiftc -DRECLAIM_RELEASE)
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/Reclaim"

# The bundle also lives outside iCloud Drive: iCloud re-adds com.apple.FinderInfo to
# bundle folders inside it, and codesign rejects that ("detritus not allowed").
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
# SwiftPM's link records SDK 15.0 (the deployment target) instead of the SDK it built with,
# so macOS runs the app in compatibility mode without Liquid Glass. Write the real SDK version.
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos 15.0 "$SDK_VERSION" -replace \
  -output "$APP/Contents/MacOS/Reclaim" "$APP/Contents/MacOS/Reclaim"
cp Support/Info.plist "$APP/Contents/"
# App icon: rendered by Support/make_icon.swift, cached next to the build output.
ICON_DIR=~/Library/Caches/Reclaim/icon
if [[ ! -f "$ICON_DIR/AppIcon.icns" || Support/make_icon.swift -nt "$ICON_DIR/AppIcon.icns" ]]; then
  rm -rf "$ICON_DIR" && mkdir -p "$ICON_DIR/AppIcon.iconset"
  swift Support/make_icon.swift "$ICON_DIR/icon_1024.png"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$ICON_DIR/icon_1024.png" --out "$ICON_DIR/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$ICON_DIR/icon_1024.png" --out "$ICON_DIR/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICON_DIR/AppIcon.iconset" -o "$ICON_DIR/AppIcon.icns"
fi
cp "$ICON_DIR/AppIcon.icns" "$APP/Contents/Resources/"
xattr -cr "$APP"

SIGN_ID="${RECLAIM_SIGN_ID:-}"
if (( ! RELEASE )) && [[ -z "$SIGN_ID" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Reclaim Dev"'; then
  SIGN_ID="Reclaim Dev"
fi
if [[ -n "$SIGN_ID" ]]; then
  codesign --force --sign "$SIGN_ID" "$APP"
  echo "Signed with \"$SIGN_ID\""
else
  codesign --force --sign - "$APP"
  (( RELEASE )) && echo "Ad-hoc signed (release)" || echo "Ad-hoc signed: macOS will ask for permissions again after each rebuild (see docs/DEVELOPMENT.md)."
fi
echo "Built $APP"
