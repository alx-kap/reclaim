# The mom test (UI overhaul Phase 7)

> **Closed 2026-12-05:** the author considered the test done ("easy to use"). Kept for reference or a later run with a new user.

Goal (UI-OVERHAUL.md §7): someone who has never seen Reclaim does 3 tasks **without asking for help**. You watch, note every hesitation, and we fix them afterwards. About 20 minutes.

## Before she sits down (on your Mac)
0. **Build this branch.** Work on M5 continues on another branch and replaces the app in `~/Library/Caches/Reclaim/build`, so build `ui-phase7` right before the session:
   ```bash
   git switch ui-phase7 && cd Reclaim && ./build.sh
   ```
1. **Turn Full Disk Access back on for Reclaim.** On 2026-12-05 it was off: Home asked "Allow Reclaim to read Messages", and Messages screens showed cached data with blank thumbnails. System Settings → Privacy & Security → Full Disk Access → Reclaim on. Relaunch and check the prompt is gone.
2. **Give task 2 something to shrink.** The test-set guard only lets Reclaim change test copies, and none exist now, so Make Videos Smaller is empty. Import 4 copies (new items in "Reclaim Test", removable later with `--remove-test-set`):
   ```bash
   open -n -F ~/Library/Caches/Reclaim/build/Reclaim.app --args --spike --import-test-set --count 4
   ```
   Home will still say "1,396 videos · 183 GB" while the screen lists only the 4 copies. Tell her beforehand: "it's in a test mode and only shows a few videos".
3. **Decide how far task 3 goes.** Deleting in System Settings deletes the attachment from Messages on every device, for good. Either let her delete one video Reclaim marks In Photos (it's in your Photos library), or stop her once she has found it in System Settings.
4. **Start from the welcome screen:** quit Reclaim, then run the command below. It shows the welcome screen once; Continue goes on to Home.
   ```bash
   open -n -F ~/Library/Caches/Reclaim/build/Reclaim.app --args --welcome
   ```
5. Close other windows. Don't hover, point or explain the app.

## What to say
"This app helps free up iCloud space. I'd like you to do three things. Think out loud. If you get stuck, try what you'd try at home; I can't help, but there are no wrong answers. It's the app being tested, not you."

## Tasks (read one at a time)
1. **"How full is your iCloud?"** Done when she says a number. Home now shows free space at once ("iCloud · 1.16 TB free"); "Add Details…" is for the breakdown.
2. **"Make your videos smaller."** Done when at least one video is shrunk *and* its original removed (Remove Originals → Reclaim's confirmation → Photos' dialog).
3. **"Remove Messages videos you already have in Photos."** Done when she has found a marked video in System Settings → General → Storage → Messages (and deleted it, if you chose that in step 3).

## What to write down
For each task: time taken, done (yes / with a hint / no), and every moment she stops, scrolls back and forth, reads a line twice, hovers without clicking, or says "hm". Note her exact words; that's where the fixes come from.

| Task | Time | Done? | Where she hesitated (her words) |
|---|---|---|---|
| 1 How full | | | |
| 2 Videos smaller | | | |
| 3 Messages videos | | | |

Afterwards ask: "What was the most confusing part?" and "What would you tell a friend this app does?"

## Afterwards
- Paste the table into a Claude session; the fixes go on branch `ui-phase7`.
- Clean up the test copies: `open -n -F ~/Library/Caches/Reclaim/build/Reclaim.app --args --spike --remove-test-set` (only deletes test material; Photos asks to confirm).

## Found in a dry run (2026-12-05, before the real test)
- Fixed: **task 1 had no answer** without copying four numbers from System Settings. Home now reads free iCloud space from Apple (`brctl quota`, ARCHITECTURE.md → iCloud quota).
- Fixed: Make Videos Smaller showed **an empty page** when every listed video was Not Included. It now says "No videos to shrink".
- Fixed: `--welcome` kept the welcome screen up after Continue.
- Left for the real test, likely trouble spots: task 3 makes her match two lists by eye (Reclaim's rows against System Settings' list), and there are two buttons that open Storage settings (step 1 and the bottom bar).
