# Reclaim

<p align="center">
  <img src="site/icon.png" alt="Reclaim app icon: a white cloud holding a storage bar, blue for used space and green for space freed" width="128">
</p>

<p align="center"><b>Free up iCloud storage on your Mac without losing your memories.</b><br>A native macOS app that shows where Photos and Messages use your iCloud space, makes videos smaller, finds duplicate and similar photos, and tells you which Messages attachments you already have in Photos.</p>

<p align="center">
  <a href="https://github.com/alx-kap/reclaim/releases/latest/download/Reclaim.zip"><b>Download for macOS</b></a> ·
  <a href="https://alx-kap.github.io/reclaim/">Website</a> ·
  macOS 15+ · Apple silicon &amp; Intel · Free and open source
</p>

<p align="center">
  <img src="site/screenshots/home.png" alt="Reclaim Home screen: an iCloud bar showing 193 GB of 200 GB used, split into Photos, Messages and everything else, a large 'You can free up 55.3 GB' figure, and three suggestions: make videos smaller, remove Messages videos you already have in Photos, and remove extra shots of the same moment" width="860">
</p>

"Your iCloud storage is full." You open Settings and Apple tells you *that* Photos uses 111 GB and Messages 59 GB, but not *what* inside them, and its only advice is to delete things or pay for a bigger plan. Reclaim goes through your library and your Messages attachments, shows exactly where the space goes, and gives you ways to get it back that don't mean throwing your memories away. The biggest one is re-encoding the videos you already have: the same videos, at a fraction of the size.

## What it does

- **Make videos smaller.** Re-encodes large 4K and 1080p videos to HEVC (H.265) at a quality you choose, after you preview a sample next to the original. A typical iPhone video ends up around half its size. The new copy keeps its date, location, favorite and albums. Reclaim checks the copy before it removes the original, which goes to Recently Deleted.
- **Messages in Photos.** Finds the photos and videos in your Messages conversations that are *already in your photo library*, so you can delete them from Messages knowing you won't lose them. Messages and Photos are stored separately in iCloud, so every photo you were sent and also saved is taking up space twice.
- **Similar Photos.** Groups bursts and near-identical shots of the same moment, suggests the best one to keep and says why (sharpest, eyes open, best faces, best light). Favorites, edited photos and photos in your albums are never suggested for removal.
- **Clutter.** Screenshots, screen recordings, photos of documents and receipts, and blurry or accidental shots, gathered into decks you go through from the keyboard: keep, delete, decide later, or file into an album.
- **See where it goes.** Your photo library by type, year and size, with its largest items; your Messages attachments by conversation, with how much of each is already in Photos; and your iCloud free space, tracked over time.
- **Safe by design.** Nothing is changed without your confirmation, followed by Apple's own. Removed photos and videos go to Recently Deleted for 30 days. Every change is written to a journal first, so an interrupted run resumes cleanly and you can see everything Reclaim did in History.
- **Private.** Everything runs on your Mac. No account, no analytics, no network connections of its own. See [PRIVACY.md](PRIVACY.md).

## Screenshots

| Make Videos Smaller | Similar Photos |
|---|---|
| ![Make Videos Smaller: a grid of video thumbnails with dates and estimated savings, three selected, quality set to Balanced, and a side panel showing one 4K video of 550 MB that would save about 325 MB](site/screenshots/videos.png) | ![Similar Photos: groups of near-identical landscape shots, the best one marked Keep with the reason "Best light" and the others marked Remove](site/screenshots/similar.png) |
| **Messages in Photos** | **Photos** |
| ![Messages in Photos: 22.1 GB in 663 videos you also have in Photos, three steps to delete them in Storage settings, and a list of the largest Messages attachments marked In Photos or Keep](site/screenshots/cleanup.png) | ![Photos: 111 GB in 10,700 items, broken down by type and by year, with the largest videos below](site/screenshots/photos.png) |

<p align="center">
  <img src="site/screenshots/messages.png" alt="Messages: 59.2 GB of attachments in 12 conversations, with a table of each conversation's size, how much can be freed and how much is also in Photos" width="760">
</p>

The screenshots use Reclaim's demo mode: stock photos and made-up conversations, not a real library.

## Install

### Option 1: Download the app

1. Download [`Reclaim.zip`](https://github.com/alx-kap/reclaim/releases/latest/download/Reclaim.zip) from the [latest release](https://github.com/alx-kap/reclaim/releases/latest) and unzip it.
2. Drag **Reclaim.app** into your Applications folder.
3. Open it. The first time, macOS says it can't verify the app, because Reclaim isn't notarized by Apple (that needs a paid developer account, and this is a free open-source project). To allow it, **right-click Reclaim.app › Open › Open**, or go to **System Settings › Privacy & Security** and click **Open Anyway**.

Or do it all with one line in Terminal:

```bash
curl -fsSL https://alx-kap.github.io/reclaim/install.sh | bash
```

That downloads the latest release into `~/Applications`, clears the quarantine flag and opens the app. [Read the script](site/install.sh) first if you like; it's 18 lines.

### Option 2: Build it yourself

You need macOS 15 and the Swift 6 toolchain, which comes with Xcode 16 or the Command Line Tools (`xcode-select --install`). There are no third-party dependencies.

```bash
git clone https://github.com/alx-kap/reclaim.git
cd reclaim
./release.sh
unzip -q -o ~/Library/Caches/Reclaim/dist/Reclaim.zip -d ~/Applications
open ~/Applications/Reclaim.app
```

Use `release.sh`, not `Reclaim/build.sh`: `build.sh` makes a development build that only changes test copies in an album named "Reclaim Test" (see [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md)). Build output goes to `~/Library/Caches/Reclaim`, never into the repository.

### Using an AI agent?

Point it at this repo and say "install Reclaim". [AGENTS.md](AGENTS.md) has exact steps.

## Getting started

1. **Make a Time Machine backup.** Removed items stay in Recently Deleted for 30 days, but a backup is the real safety net.
2. **Open Reclaim and allow access.** The welcome screen asks for three permissions, each with its own Allow button:
   - **Photos**, to measure your library and, when you confirm, to make the changes you chose.
   - **Messages** (optional). A folder picker opens on your Messages folder, then on its Attachments folder; click Allow in each. That's all Reclaim can see: no Full Disk Access. It reads a copy of the Messages database and never changes Messages.
   - **Contacts** (optional), to show names instead of phone numbers.
3. **Look at Home.** It shows how full your iCloud is, how much Reclaim thinks you can free, and the suggestions ordered by how much each would save. Click **Start** on one.
4. **Check the numbers in Apple's own settings** afterwards (System Settings › your name › iCloud). iCloud can take a while to catch up after you delete things; Reclaim notes your free space every day so you can watch it go up.

## How each tool works

### Make Videos Smaller

Videos are usually most of a photo library, and iPhones record them at high bitrates. Reclaim re-encodes them with Apple's hardware HEVC encoder at a constant quality, which keeps detailed scenes sharp and squeezes simple ones hard.

1. **Pick videos.** The grid lists 4K and 1080p videos, sorted by how much each would save (or by size, newest, oldest). Filter by resolution, age or size. Nothing is selected for you.
2. **Pick a quality.** **Small**, **Balanced** (the default) or **High quality**, for all videos or per video. **Preview 10 Seconds** encodes a short clip so you can compare it with the original side by side, zoomed in and frame by frame, before committing.
3. **Shrink.** For each video Reclaim downloads the original from iCloud if needed, encodes the new copy, checks it (duration, tracks, metadata) and adds it to your library with the original's date, location, favorite and albums. Live progress is shown per video. You can pause and resume, and a run that's interrupted, even by a crash, picks up where it left off. **Show Queue** lists what's next: drag to reorder, remove a video, or add more while it runs. **Cancel** stops at any point, deletes the temporary files and leaves your originals as they are.
4. **Review, then remove.** New copies appear next to the originals. Play them, compare them full length, or undo any of them. When you're happy, **Remove Originals** sends the originals to Recently Deleted after Apple's own confirmation.

Reclaim skips videos it can't round-trip safely: slow motion, Cinematic, spatial, edited videos, videos in shared albums, and anything 720p or lower. Dolby Vision HDR, timecode and timed metadata tracks are carried over.

### Messages in Photos

When someone sends you a photo and you save it, iCloud stores it twice: once in Messages, once in Photos. Reclaim compares every Messages attachment on your Mac with your photo library, by file size and capture time first and then by the pixels themselves, and marks the ones that are already in Photos.

Reclaim never deletes anything in Messages: deleting attachments only frees iCloud space when it happens in Messages itself or in **System Settings › General › Storage › Messages**. So the screen walks you through it:

1. **Open the Messages list in Storage settings.** Reclaim's list mirrors Apple's: the same 400 largest attachments, in the same order, with the same names and sizes.
2. **Delete the videos marked In Photos.** Rows marked **Keep** aren't in your library; leave them, or save them first with **Save Attachments…** in the Messages view.
3. **Watch iCloud free space.** Rows drop off Reclaim's list as you delete them, and the counter shows what you've freed.

The Messages view also ranks your conversations by how much they could free and shows each one's largest attachments, with a side-by-side comparison of any attachment and its match in Photos.

### Similar Photos

Reclaim finds runs of photos taken seconds apart that look nearly the same, scores each shot (sharpness, open eyes, faces, exposure, size) and suggests one to keep. Click a photo to switch it between Keep and Remove. Open a photo full size to look closer: ← and → step through the group and **K** keeps the one you're looking at. Confirm a group, or **Confirm All** when you've been through them. Favorites and albums move to the photo you keep.

### Clutter

Four decks: **Screenshots**, **Screen Recordings**, **Documents & Receipts** and **Blurry & Accidental**. Go through them one item at a time: **K** keep, **D** delete, **L** later, **1–9** file into one of your pinned albums, **U** undo. Items you mark Delete are removed only after you confirm, and Apple asks too.

### Your storage

- **Photos:** totals by type (videos, Live Photos, photos, screenshots) and by year, plus your largest items. Open any item to preview it, make it smaller or delete it.
- **Messages:** attachments by conversation and by kind, how much each conversation could free and how much is already in Photos.
- **History:** what Reclaim changed, by day, with the space saved.
- **Export Audit** (⌘E) writes a Markdown summary and CSV files you can keep or share. Names are left out of the summary.

## What Reclaim won't do

- **Change or delete anything in Messages.** It only reads a copy of the database and the attachment files.
- **Delete without asking.** Every removal needs your confirmation in Reclaim and then Apple's own.
- **Pre-select favorites, edited photos or photos in your albums.** They can be offered; you choose.
- **Touch media it can't copy faithfully:** slow motion, Cinematic, spatial and edited videos, shared albums, and shared-library items you don't own.
- **Send anything anywhere.** No analytics, no crash reports, no update checks, no account.

## Keyboard shortcuts

| Action | Shortcut |
|---|---|
| Go to Home, Make Videos Smaller, Similar Photos, Clutter, Messages in Photos, Photos, Messages, History | `⌘1` … `⌘8` |
| Check again (rescan) | `⌘R` |
| Export audit | `⌘E` |
| Deselect all videos | `⇧⌘A` |
| Cancel shrinking videos | `⌘.` |
| Similar Photos preview: keep this one / previous / next | `K` / `←` / `→` |
| Clutter: keep / delete / later / undo | `K` / `D` / `L` / `U` |
| Clutter: file into pinned album | `1` … `9` |
| Video player: play or pause / step one frame | `Space` / `←` `→` |

## FAQ

**Is it really free?**
Yes. Reclaim is open source under the GPL-3.0, with no trial, no subscription, no ads and no "upgrade to delete" button.

**Will my videos look worse?**
At **Balanced**, the difference is very hard to see at normal viewing size; that's why the preview exists, so you can judge on your own videos before anything is replaced. **High quality** saves less and keeps even more detail. Originals stay in Recently Deleted for 30 days, and Reclaim can undo a replacement.

**How much space will I get back?**
It depends on your library. Video is usually the biggest share: a 4K or 1080p iPhone video typically shrinks to around half at Balanced. Home shows Reclaim's estimate for your library before you start, and the Messages in Photos figure is exact.

**Does it work with "Optimize Mac Storage"?**
Yes. When a video's original is only in iCloud, Reclaim asks Photos to download it, encodes it and then deletes its temporary copy. You need some free disk space while it works.

**Why do I have to delete Messages attachments myself?**
Because only deletions made in Messages or in Apple's Storage settings free iCloud space. Deleting the files directly can corrupt Messages and frees nothing, and Apple offers no way for another app to delete Messages attachments. Reclaim tells you exactly which rows are safe.

**Why isn't it on the Mac App Store, or notarized?**
Notarizing needs a paid Apple developer account, and this is a free side project. The code is all here, and you can build it yourself in a minute.

**Does it support Shared Library?**
Reclaim measures everything, but only changes items you own. Shared-library items added by someone else are left alone.

**How is it different from CleanMyMac, Gemini Photos or PhotoSweeper?**
Those mostly find junk and duplicates for you to delete. Reclaim is built around iCloud space: it shrinks videos instead of deleting them, cross-checks Messages against Photos, verifies every replacement before removing anything, and is free and open source.

## How it's built

Reclaim is a SwiftUI app for macOS 15 and later, written in Swift 6 with no third-party dependencies and packaged with Swift Package Manager. It uses PhotoKit for the library, AVFoundation and VideoToolbox for encoding, Vision for similarity and quality scores, and SQLite (through the system's `SQLite3`) for its index and journal.

```
Reclaim/
  Package.swift
  build.sh                      Development build (only touches test albums)
  Sources/ReclaimCore/          All logic, no UI; unit-tested
    Photos/                     Library scanner and thumbnails
    Messages/                   Read-only Messages scanner, Photos matcher, iCloud figures
    Encode/                     HEVC re-encoder, quality checks
    Replace/                    Replace engine, journal and safety guard
    Similarity/                 Similar groups and best-shot scoring
    Clutter/                    Screenshot, document and blur detection
    Demo/                       Sample data for screenshots (--demo)
  Sources/Reclaim/              SwiftUI views and view models
  Support/                      Info.plist and the icon generator
  Tests/
release.sh                      Builds the public Reclaim.zip
screenshots.sh                  Retakes the screenshots from demo mode
site/                           The website (GitHub Pages)
docs/                           Plan, architecture notes and research
```

Developer notes are in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and the platform research behind the design is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md). Run the tests with:

```bash
cd Reclaim && swift test --scratch-path ~/Library/Caches/Reclaim/swiftpm-test
```

## Contributing

Issues and pull requests are welcome. If Reclaim gets a number wrong compared with Apple's own figures, or skips a video it shouldn't, please open an issue with the details (no need to include your photos).

## License

[GPL-3.0](LICENSE). The Reclaim name and app icon are not covered by the license.

Not affiliated with Apple. iCloud, Photos and Messages are trademarks of Apple Inc.

---

<sub>Keywords: free up iCloud storage on Mac, iCloud storage full, reduce iCloud Photos size, compress videos in Photos library, HEVC video compressor for Mac, shrink iPhone videos, Messages taking up iCloud space, delete Messages attachments already in Photos, duplicate photos finder, similar photos cleaner, screenshots cleanup, free CleanMyMac alternative, free Gemini Photos alternative, open-source Mac app, SwiftUI.</sub>
