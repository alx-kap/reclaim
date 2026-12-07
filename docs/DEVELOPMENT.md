# Developing Reclaim

## Requirements
macOS 15+ (developed on macOS 27.2), Xcode 27 / Swift 6.4. No third-party dependencies.

## Build, run, test
```bash
cd Reclaim
./build.sh                  # → ~/Library/Caches/Reclaim/build/Reclaim.app (outside iCloud Drive)   (add --universal for arm64 + x86_64)
open ~/Library/Caches/Reclaim/build/Reclaim.app
swift test --scratch-path ~/Library/Caches/Reclaim/swiftpm-test
```
The repo lives in iCloud Drive (for backup). SwiftPM output therefore goes to `~/Library/Caches/Reclaim/`, because codesign fails on iCloud's extended attributes and build output shouldn't sync. To use Xcode for debugging, open `Reclaim/Package.swift`; but test anything permission-related with the app bundle from `build.sh`, since privacy prompts need the bundle's Info.plist.

## Spike runner (M1)
`open -n -F ~/Library/Caches/Reclaim/build/Reclaim.app --args --spike` runs the S1–S4 probes and writes an aggregate-only report to `~/Library/Caches/Reclaim/spikes/`. Add `--no-photos` to skip the Photos scan. Use `-n -F`: plain `open … --args` once launched the app without its arguments.

## Stable signing (do this once)
macOS remembers Photos and Contacts permissions per code signature. Ad-hoc signatures change on every build, so without this you'd re-grant them after every rebuild. (The Messages folder grants survived re-signing in a test, ARCHITECTURE.md → S3b.)

1. Open **Keychain Access** → menu **Keychain Access → Certificate Assistant → Create a Certificate…**
2. Name: `Reclaim Dev` · Identity Type: **Self Signed Root** · Certificate Type: **Code Signing** → Create.
3. Rebuild. `build.sh` finds the identity automatically and prints `Signed with "Reclaim Dev"`.
4. Allow Messages once from the welcome screen (`--welcome`): two folder pickers. A dev build that still has Full Disk Access passes the check without them.

(Override the identity with `RECLAIM_SIGN_ID="..." ./build.sh`.)

## Permissions the app uses
| Permission | Why | How it's granted |
|---|---|---|
| Photos (read/write) | scan, and later replace/delete with confirmation | system prompt on first use |
| Messages folders (read) | read a copy of `~/Library/Messages/chat.db` and the files in `Attachments` | Allow → two `NSOpenPanel`s, one per folder (`MessagesAccessPanel`); bookmarks kept as a fallback |
| Contacts (optional) | show names instead of numbers | system prompt |

Reset during testing: `tccutil reset Photos local.reclaim.app` (same for `Contacts`, `SystemPolicyAllFiles`).
To see the Messages folder pickers again, run a copy of the app with a different `CFBundleIdentifier` (re-sign it ad hoc) and `--welcome`; the folder grants belong to the bundle id.

## Testing destructive features safely
PhotoKit only works on the **System Photo Library**. Do **not** switch the main account's System Photo Library to a test library: that turns off iCloud Photos for the real 400 GB library, and turning it back on means a long re-sync.

Instead (decided 2026-12-04, replacing the earlier separate-account plan) destructive features are tested in the real library, **on imported copies only**:
1. **Test set.** `open -n -F ~/Library/Caches/Reclaim/build/Reclaim.app --args --spike --import-test-set` copies a handful of real videos (first ~12 s, passthrough so Dolby Vision, timed metadata and file metadata stay) into the library as *new* items, in the album **"Reclaim Test"**. It varies them to cover the carry-over matrix (favorite, hidden, a second album "Reclaim Test B", location, HDR/Dolby Vision, 4K/1080p, 30/60 fps). Every created item is written to the registry `~/Library/Application Support/Reclaim/test-set.json`.
2. **Guard.** Dev builds only: release builds (`./release.sh`) lift it (author's decision, 2026-12-07). `TestSetGuard` (ReclaimCore/Replace) is checked by every replace/delete path right before it changes Photos: each item must be in "Reclaim Test" *and* in the registry. Items the replace engine creates are added to the registry. An item a person drags into the album by hand is still refused.
3. **Safety nets as usual:** Reclaim's confirmation, Apple's system confirmation, Recently Deleted (30 days). Make a Time Machine backup before the first destructive run.
More test sets, registered the same way: `--spike --similar-test-set [--count N]` (copies of similar-photo and duplicate-video groups, M4) and `--spike --clutter-test-set [--count N]` (copies of screenshots, documents and blurry shots, M5; they show a "Test copy" tag in Clutter). `--spike --clutter-survey` is read-only: category counts and contact sheets for the blur rule.
4. **Clean up:** `--spike --remove-test-set` deletes the registered items (to Recently Deleted, with the system confirmation) and the albums.

**Trial on real videos (2026-12-04, for the M3 20-video run).** The author makes an album named **"Reclaim Trial"** in Photos and puts the videos to try in it (≤ 25; the guard refuses everything in the album above that). Shrink Videos then lists them next to the test copies. Everything else stays the same: Compare and Undo while Ready, Remove Originals with Apple's confirmation, Recently Deleted for 30 days. Replacements carry the album membership, so they appear in "Reclaim Trial" too. Make a Time Machine backup first. Claude never adds videos to this album.

Side effects to know: the copies sync to iCloud and the author's devices while they exist (a few hundred MB), and they appear in the timeline at their original dates. **Don't merge them in Photos → Duplicates**: a merge could keep the copy and delete the original.

The real library is fine for read-only work (M1 audit, M2 analysis, M4 grouping/scoring with "add to album" actions only).

## Workflow
- One branch per milestone (`m1-audit`, …), small commits.
- At the end of a session update `docs/PLAN.md` → Status + Session log, and record new platform facts in `docs/ARCHITECTURE.md` → "Verified on this Mac".
