# Reclaim

A free, open-source Mac app that helps you get your iCloud storage back, without just telling you to delete everything.

Apple shows you *that* Photos and Messages use hundreds of gigabytes, but not *where* or *what to do about it*. Reclaim shows where the space goes and gives you safe ways to recover it:

- **Make Videos Smaller.** Re-encodes large 4K and 1080p videos to HEVC at a quality you pick, after you compare a sample. The new copy keeps the date, location, favorite and albums. Reclaim checks the copy before it removes the original, which goes to Recently Deleted.
- **Similar Photos.** Groups bursts and near-identical shots, suggests the one to keep and says why. Favorites and albums move to the photo you keep.
- **Clutter.** Screenshots, screen recordings, documents and receipts, and blurry or accidental shots, to go through by keyboard: keep, delete or file into an album.
- **Messages in Photos.** Finds the Messages attachments you already have in your photo library, so you can delete them from Messages knowing you won't lose them.
- **Where it goes.** Your photo library by type, year and size; Messages attachments by conversation; your iCloud space over time.

Nothing is changed or deleted without your confirmation, followed by Apple's own. Everything runs on your Mac. See [PRIVACY.md](PRIVACY.md).

## Install
Requires macOS 15 or later, on Apple silicon or Intel.

1. Download `Reclaim.zip` from the [latest release](https://github.com/alx-kap/Reclaim/releases/latest) and unzip it.
2. Move `Reclaim.app` to Applications.
3. Open it. Reclaim is free and not notarized by Apple, so macOS blocks it the first time. Open **System Settings → Privacy & Security**, scroll down to the message about Reclaim and click **Open Anyway**.

Or, in Terminal:
```bash
curl -L -o /tmp/Reclaim.zip https://github.com/alx-kap/Reclaim/releases/latest/download/Reclaim.zip
unzip -q -o /tmp/Reclaim.zip -d /Applications
xattr -dr com.apple.quarantine /Applications/Reclaim.app
open /Applications/Reclaim.app
```

### Permissions
- **Photos** (asked on first launch): to measure your library and, when you confirm, to make the changes you chose.
- **Messages** (optional): click Allow on the welcome screen. A folder picker opens on your Messages folder, then on its Attachments folder; click Allow in each. That's all Reclaim can see: no Full Disk Access. It reads a copy of the Messages database and the attachment files, and never changes Messages.
- **Contacts** (optional): shows names instead of phone numbers in the Messages breakdown.


## What Reclaim won't do
- Change or delete anything in Messages. Deleting attachments only frees iCloud space when it happens in Messages or in System Settings → General → Storage → Messages, so Reclaim shows you what's safe and you delete it there.
- Re-encode slow motion, Cinematic, spatial or edited videos, videos in shared albums, or videos at 720p or lower.
- Pre-select favorites or anything in your own albums. They are offered; you choose.

## Before you start
Make a Time Machine backup. Removed items stay in Photos' Recently Deleted album for 30 days, but a backup is the real safety net.

## Build from source
Requires macOS 15+ and Xcode 16 or the Swift 6 toolchain. No third-party dependencies.
```bash
git clone https://github.com/alx-kap/Reclaim.git
cd Reclaim/Reclaim && ./build.sh
open ~/Library/Caches/Reclaim/build/Reclaim.app
```
Builds from `build.sh` are development builds: they only change test copies in an album named "Reclaim Test" (see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)). `./release.sh` makes the public build that works on your whole library.

## License
[GPL-3.0](LICENSE). The Reclaim name and app icon are not covered by the license.
