#!/bin/zsh
# Retakes the README and website screenshots from demo mode (stock photos, made-up data;
# see Reclaim/Sources/ReclaimCore/Demo/DemoLibrary.swift). Nothing from your own library is shown.
#
# Needs: stock JPEGs in ~/Library/Caches/Reclaim Demo/images (any photos; none are in the repo),
# and Screen Recording permission for the demo copy (macOS asks on the first run).
# Usage: ./screenshots.sh [screen ...]   screens: welcome home videos queue similar cleanup photos messages
set -euo pipefail
cd "$(dirname "$0")"
DEMO=~/Library/Caches/Reclaim\ Demo
APP="$DEMO/Reclaim Demo.app"
OUT=site/screenshots

# A release build, copied under its own bundle ID so it never shares settings with the real app.
Reclaim/build.sh --release
pkill -f "Reclaim Demo.app/Contents/MacOS/Reclaim" || true
rm -rf "$APP" && cp -R ~/Library/Caches/Reclaim/release/Reclaim.app "$APP"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier local.reclaim.demo" "$APP/Contents/Info.plist"
xattr -cr "$APP"
# A stable signature keeps the Screen Recording permission across rebuilds.
if security find-identity -p codesigning 2>/dev/null | grep -q '"Reclaim Dev"'; then
  codesign --force --sign "Reclaim Dev" "$APP"
else
  codesign --force --sign - "$APP"
fi

shots=(${@})
(( ${#shots} )) || shots=(home videos similar cleanup photos messages)
mkdir -p "$OUT"
for shot in $shots; do
  extra=(); [[ $shot == welcome ]] && extra=(--welcome)
  # Each launch opens one screen, saves it and quits. Retry until the window was frontmost
  # (active look): the close button is red.
  for attempt in 1 2 3 4; do
    rm -f "$DEMO/screenshots/$shot.png"
    open -n -W "$APP" --args --demo --light --demo-shot $shot $extra
    red=$(swift - "$DEMO/screenshots/$shot.png" <<'EOF'
import AppKit
let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
var best = 0.0
for x in 20..<80 { for y in 20..<70 { if let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) {
    best = max(best, Double(c.redComponent - (c.greenComponent + c.blueComponent) / 2)) } } }
print(best > 0.4 ? "yes" : "no")
EOF
)
    [[ $red == yes ]] && break
  done
  sips -Z 2400 "$DEMO/screenshots/$shot.png" --out "$OUT/$shot.png" >/dev/null
  echo "$OUT/$shot.png"
done
