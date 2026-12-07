#!/bin/zsh
# Builds Reclaim.app (dev build) into ~/Library/Caches/Reclaim/build.
#   --universal  Apple silicon + Intel.
#   --release    Public release build (used by ../release.sh): compiled with RECLAIM_RELEASE,
#                which lifts TestSetGuard so Reclaim works on the whole library, into
#                ~/Library/Caches/Reclaim/release. Ad-hoc signed unless RECLAIM_SIGN_ID is set
#                (the author's own copy: keeps permissions across rebuilds). Dev builds never set it.
#
# Signing: macOS privacy permissions (Photos, Full Disk Access, Contacts) are tied to the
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
