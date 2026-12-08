# Installing Reclaim (instructions for AI agents)

Reclaim is a native macOS app that shows where iCloud storage goes in Photos and Messages and frees it safely: shrinking videos, removing similar photos and clutter, and finding Messages attachments already in Photos. If a user asks you to install it, do this.

Contributors working on the code: read [CLAUDE.md](CLAUDE.md) instead.

## Requirements
- macOS 15 (Sequoia) or later. Check with `sw_vers -productVersion`. Stop and tell the user if it's older.
- Apple silicon or Intel. The prebuilt app is universal.

## Install the prebuilt app
```bash
curl -L -o /tmp/Reclaim.zip https://github.com/alx-kap/reclaim/releases/latest/download/Reclaim.zip
unzip -q -o /tmp/Reclaim.zip -d /Applications
xattr -dr com.apple.quarantine /Applications/Reclaim.app
open /Applications/Reclaim.app
```
The app is ad-hoc signed, not notarized. Removing the quarantine flag as above avoids the Gatekeeper prompt.

Or run the install script, which does the same into `~/Applications` (it's short; read it first): `curl -fsSL https://alx-kap.github.io/reclaim/install.sh | bash`

## Or build from source
Requires the Swift 6 toolchain (Xcode 16+ or `xcode-select --install`). No third-party dependencies.
```bash
git clone https://github.com/alx-kap/reclaim.git
cd reclaim && ./release.sh
unzip -q -o ~/Library/Caches/Reclaim/dist/Reclaim.zip -d /Applications
```
Use `release.sh`, not `Reclaim/build.sh`: the latter makes a development build that only works on test albums.

## After installing
- Reclaim asks for Photos access on first launch. For Messages the user clicks Allow on the welcome screen and then Allow in two folder pickers (the Messages folder, then its Attachments folder). No Full Disk Access is needed. Tell them to; don't try to automate it.
- Suggest a Time Machine backup before they remove anything.
- Reclaim never deletes without the user's confirmation and Apple's. Don't drive its delete or replace buttons for the user.
