#!/bin/bash
# Installs the latest Reclaim release into ~/Applications.
# Usage: curl -fsSL https://alx-kap.github.io/reclaim/install.sh | bash
set -euo pipefail
[[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 15 ]] || { echo "Reclaim needs macOS 15 or later."; exit 1; }
URL=https://github.com/alx-kap/reclaim/releases/latest/download/Reclaim.zip
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo "Downloading Reclaim…"
curl -fsSL -o "$TMP/Reclaim.zip" "$URL"
mkdir -p ~/Applications
pkill -x Reclaim 2>/dev/null || true
rm -rf ~/Applications/Reclaim.app
unzip -q -o "$TMP/Reclaim.zip" -d ~/Applications
# Reclaim is ad-hoc signed, not notarized. Clearing the quarantine flag skips the Gatekeeper prompt.
xattr -dr com.apple.quarantine ~/Applications/Reclaim.app 2>/dev/null || true
echo "Installed ~/Applications/Reclaim.app"
open ~/Applications/Reclaim.app
