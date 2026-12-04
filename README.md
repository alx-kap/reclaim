# Reclaim

A free, open-source Mac app that helps you get your iCloud storage back — without just telling you to delete everything.

Apple shows you *that* Photos and Messages are using hundreds of gigabytes, but not *where* or *what to do about it*. Reclaim shows exactly where the space goes and gives you safe ways to recover it:

- **See where it goes** — your photo library by type, year and size; Messages attachments by conversation.
- **Shrink without deleting** — re-encode oversized videos, convert old JPEG/RAW to HEIC, turn Live Photos into stills, keeping dates, locations, favorites and albums.
- **Pick the best shot** — groups bursts and near-identical photos, picks the keeper and tells you why.
- **Clean up Messages** — finds the conversations using the most space and the attachments you already have in your photo library, and helps you archive the rest before deleting.
- **Archive** — move old originals to an external drive, verified, then remove them from iCloud.

Nothing is changed or deleted without your confirmation. Everything runs on your Mac.

> Status: early development. See [docs/PLAN.md](docs/PLAN.md).

## Build from source
Requires macOS 15+ and Xcode (or the Swift toolchain).
```bash
cd Reclaim && ./build.sh
open ~/Library/Caches/Reclaim/build/Reclaim.app
```

## License
MIT
