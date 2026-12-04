#!/bin/zsh
# Builds Reclaim.app into ./build. Pass --universal for an Apple silicon + Intel build.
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
SCRATCH=~/Library/Caches/Reclaim/swiftpm
FLAGS=(-c release --scratch-path "$SCRATCH")
[[ "${1:-}" == "--universal" ]] && FLAGS+=(--arch arm64 --arch x86_64)
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)/Reclaim"

# The bundle also lives outside iCloud Drive: iCloud re-adds com.apple.FinderInfo to
# bundle folders inside it, and codesign rejects that ("detritus not allowed").
APP=~/Library/Caches/Reclaim/build/Reclaim.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/"
cp Support/Info.plist "$APP/Contents/"
xattr -cr "$APP"

SIGN_ID="${RECLAIM_SIGN_ID:-}"
if [[ -z "$SIGN_ID" ]] && security find-identity -p codesigning 2>/dev/null | grep -q '"Reclaim Dev"'; then
  SIGN_ID="Reclaim Dev"
fi
if [[ -n "$SIGN_ID" ]]; then
  codesign --force --sign "$SIGN_ID" "$APP"
  echo "Signed with \"$SIGN_ID\""
else
  codesign --force --sign - "$APP"
  echo "Ad-hoc signed: macOS will ask for permissions again after each rebuild (see docs/DEVELOPMENT.md)."
fi
echo "Built $APP"
