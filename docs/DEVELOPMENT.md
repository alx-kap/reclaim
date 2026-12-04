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
macOS remembers permissions (Photos, Full Disk Access, Contacts) per code signature. Ad-hoc signatures change on every build, so without this you'd re-grant Full Disk Access after every rebuild.

1. Open **Keychain Access** → menu **Keychain Access → Certificate Assistant → Create a Certificate…**
2. Name: `Reclaim Dev` · Identity Type: **Self Signed Root** · Certificate Type: **Code Signing** → Create.
3. Rebuild. `build.sh` finds the identity automatically and prints `Signed with "Reclaim Dev"`.
4. Grant Full Disk Access once: System Settings → Privacy & Security → Full Disk Access → + → `~/Library/Caches/Reclaim/build/Reclaim.app` (press ⌘⇧G in the file dialog and paste the path).

(Override the identity with `RECLAIM_SIGN_ID="..." ./build.sh`.)

## Permissions the app uses
| Permission | Why | How it's granted |
|---|---|---|
| Photos (read/write) | scan, and later replace/delete with confirmation | system prompt on first use |
| Full Disk Access | read a copy of `~/Library/Messages/chat.db` | user adds the app in System Settings (app shows a button that opens the pane) |
| Contacts (optional) | show names instead of numbers | system prompt |

Reset during testing: `tccutil reset Photos local.reclaim.app` (same for `Contacts`, `SystemPolicyAllFiles`).

## Testing destructive features safely
PhotoKit only works on the **System Photo Library**. Do **not** switch the main account's System Photo Library to a test library: that turns off iCloud Photos for the real 400 GB library, and turning it back on means a long re-sync.

Instead use a **separate macOS user account** that isn't signed into iCloud:
1. System Settings → Users & Groups → Add User (e.g. "Reclaim Test").
2. Log in, open Photos once, import a test set: Live Photos, a burst, RAW+JPEG, HEIC/JPEG, 4K/1080p/slo-mo/Cinematic videos, screenshots, items that are favorited/hidden/edited/in albums/with location.
3. Copy `Reclaim.app` to `/Users/Shared/` and run it from there.

The real library is fine for read-only work (M1 audit, M2 analysis, M4 grouping/scoring with "add to album" actions only).

## Workflow
- One branch per milestone (`m1-audit`, …), small commits.
- At the end of a session update `docs/PLAN.md` → Status + Session log, and record new platform facts in `docs/ARCHITECTURE.md` → "Verified on this Mac".
