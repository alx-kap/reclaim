# Privacy

Reclaim runs entirely on your Mac.

- **No network.** Reclaim makes no network connections of its own: no analytics, no crash reports, no update checks, no accounts. The only downloads are originals that Photos fetches from iCloud through Apple's own frameworks when a video is compared or shrunk.
- **What it reads.** Your photo library through Apple's Photos framework; a copy of the Messages database (`~/Library/Messages/chat.db`) and its attachment files (to measure them and compare them with your photos), from the two Messages folders you allow; your contacts' names, when you allow it, to label conversations; your iCloud free space as macOS reports it.
- **What it writes.** Only what you confirm: new, smaller copies of videos you chose, and deletions you approved (to Recently Deleted). It never writes to Messages.
- **What it keeps.** A cache of measurements, a journal of every change it made (so it can resume or show history) and your choices, in `~/Library/Application Support/Reclaim` and `~/Library/Caches/Reclaim`. Deleting those folders removes everything Reclaim stored.
- **Exports.** Reports and saved attachments are written only where you choose.

Reclaim is open source, so you can check all of this in the code.
