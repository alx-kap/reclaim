# Reclaim — product plan

_Created 2026-12-03 from the planning conversation and competitor research (`docs/research/competitors.md`)._

## Status
- [x] **M0 — Project scaffold** (2026-12-03): Swift package (`ReclaimCore` + `Reclaim` app + tests), `build.sh`, Info.plist, docs.
- [x] **M1 — Read-only storage audit** (2026-12-03, branch `m1-audit`, not merged)
  - [x] Spikes S1–S4 (2026-12-03) — findings in ARCHITECTURE.md → Verified. Photos 430.7 GB measured (Apple ≈400); Messages 148 GB (`total_bytes`, which turned out to include Live Photo videos) vs Apple's 217 GB (69 GB gap open). Video dominates both: 357 GB in Photos, 94 GB in Messages.
  - [x] 1 PhotoScanner (2026-12-03: `AssetRecord`/`ResourceRecord` model, batched `AsyncThrowingStream` scan with progress, cancellation and a user-album map; verified on the real library) · [x] 2 MessagesScanner (2026-12-03: snapshot → `AttachmentRecord`/`ConversationRecord`, on-disk check, Live Photo video and local-copy bytes, per-chat totals; fixture-tested; 5.5 s on the real data) · [x] 3 IndexStore (2026-12-03: SQLite cache + `AuditIndexer`; Photos incremental via persistent change tokens, Messages full rescan by design; cache loads in 0.04 s) · [x] 4 SavingsEstimator (2026-12-03: 8 levers with formulas and exclusions, Photos/Messages breakdowns; biggest: video re-encode ~231 GB, Messages large videos ~86 GB) · [x] 5 UI (2026-12-03: onboarding with the three permissions, Overview with Apple figures vs measured and ranked levers, Photos tab with types/years/largest 200 + detail, Messages tab with types/years/conversation table + largest attachments; checked on the real data) · [x] 6 Export (summary.md shareable without names; levers/photos/conversations CSV)
- [x] **M3 — Replace engine + video re-encoder** (2026-12-04, merged into `main` locally). Closed by the author after the 10-video trial (plan said 20; 10 judged enough): all verified, savings −10.1% vs estimate. Open follow-ups: UI polish pass, guided undo for Shrunk videos, optional "worth it" bar (≥ ~25% saved)
  - [x] Encoder pieces: original downloader, video probe, HEVC re-encoder, PSNR + side-by-side (2026-12-03, tested on synthetic videos)
  - [x] Calibration, first pass on 13 real videos: ~207 GB projected (estimator 231 GB); quality too low at 720p/1080p60 HDR — tune the table (ARCHITECTURE.md → Verified)
  - [x] Encoder comparison (2026-12-04): constant quality beats the fixed-bitrate table on size *and* quality; parallel encodes don't help (ARCHITECTURE.md → Verified)
  - [x] Decision (author, 2026-12-04): **no 720p** (or SD) re-encoding; **quality picked per video** (batch default + per-video override)
  - [x] Finer CQ sweep 0.45–0.575 (2026-12-04): ~210 / 184 / 140 / 116 / 93 GB; values are quantized (0.475 = 0.50)
  - [x] Presets confirmed and wired (2026-12-04): Small 0.45 · Balanced 0.50 · High 0.55 (`ReencodeProfile`); estimator uses measured ratios, 4K/1080p only → **~184 GB** (Balanced) from 1,406 videos
  - [x] Dropped `meta` tracks / Dolby Vision (2026-12-04): both are now carried over; verified on 8 real clips (`--spike --carryover`) and a timed-metadata unit test
  - [x] Test setup (2026-12-04): `TestSetGuard` + registry; test-set import/remove spike (copies only, "Reclaim Test" album)
  - [x] Replace engine + journal (2026-12-04): `Replace/ReplaceJournal` (SQLite, event log, never dropped) + `Replace/ReplaceEngine` (plan → download → encode → file check → create → asset check; delete originals as a separate, guarded, journaled call; resumable). First run: 6/6 test copies verified, 462 → 180 MB
  - [x] Author checked the replacements in Photos and OK'd the first deletion (2026-12-04): 6 originals → Recently Deleted, 281.9 MB saved, replacements and real sources verified afterwards
  - [x] Crash/resume test (2026-12-04): 5 crash points (`--crash-at`), every one resumed correctly, no duplicates, nothing lost
  - [x] UI, functional first pass (2026-12-04): "Shrink Videos" tab — candidate list (test album only) with sizes and measured/estimated "after", batch quality + per-video menu, Select All, Shrink/Pause/Resume, live per-row status and progress rings, detail column with an animated "What happens" step list, 10-second Preview Quality + synced side-by-side Compare sheet, "ready and checked" banner → Remove Originals (confirmation + Apple's dialog), Shrunk and Not-included sections. Checked in the app: 5 test videos shrunk from the UI, preview + compare work
  - [x] Full-length Compare and Undo for ready videos (2026-12-04): Compare plays the original and the new copy from Photos (`PHImageManager.requestAVAsset`) side by side with a shared scrubber, frame stepping and synced 2×/4× zoom; Undo deletes the new copy (journal `reverting` → `reverted`, guarded, Apple's confirmation) and keeps the original. Compare player now requests HDR (washed-out preview fixed, confirmed by the author)
  - [x] Play button for Shrunk videos (2026-12-04): full-length player with scrubber, frame step, zoom (original is in Recently Deleted, which PhotoKit can't read)
  - [x] Small gaps (2026-12-04): filters (resolution, age, size) and sort (biggest saving, largest, newest, oldest) — videos being worked on never hide; results summary after a run or removal (counts, saved, skipped/failed with reasons in a popover); a previewed video's download is reused (APFS clone) and preview files are cleared once the video is done. Checked in the app with 3 fresh test copies
  - [ ] Guided undo for Shrunk videos (recover in Photos → Reclaim deletes the new copy); optional
  - [ ] UI polish pass (author wants a professional, native feel with explanatory motion; deferred). Includes removing/minimizing the explanatory subtext throughout the app (e.g. the hint next to the quality picker): it reads as AI-written
- [ ] **M2 — Messages toolkit** (started 2026-12-04, branch `m2-messages`)
  - [x] 1 Conversation triage (2026-12-04): `ConversationTriage` ranks chats by "Can free" (already in Photos + videos ≥ 10 MB not in Photos, disjoint); suggestions per chat (Already in Photos / Videos over 10 MB / Older than a year; they overlap and aren't added). Messages table is sortable, defaults to Can free; detail shows Suggestions. Checked in the app
  - [x] 2 Already in Photos, engine (2026-12-04): `PhotosMatch` candidates (identical size anywhere / capture time to the second / ±3 days of the message, shape must agree) → pixel decision (`PixelSignature`, 32 px correlation + dHash, 128 px second check for same-picture; videos by first frame when the original is local, else strict metadata). Vision feature prints rejected for the decision (ARCHITECTURE.md). Full run on the real data: **62.7 GB of 134.7 GB** of image/video attachments on this Mac are already in Photos (6,683 items; 54.1 GB identical files). Cold run 4.3 min, cached in `~/Library/Caches/Reclaim/matches.sqlite`. Shown in the Messages tab (tile, "In Photos" column, badges per attachment)
  - [x] 2b Side-by-side preview (2026-12-04): conversation detail has Largest / In Photos lists; a matched attachment opens `MatchCompareSheet` (Messages file vs Photos item, sizes and dates, method; videos play side by side; Photos side streams a medium-quality preview instead of downloading the original). Checked in the app on a video and a photo match
  - [ ] 3 Not-downloaded attachments marked "can't be checked" · [x] 4 Save before deleting (2026-12-04): `AttachmentExporter` copies a conversation's attachments (Not in Photos / All, link previews left out, Live Photo videos included) to `Reclaim Export <date>/<Conversation>/<YYYY>/<YYYY-MM-DD HHMM> — <name>`, file dates set, `manifest.csv` with SHA-256; space check first. "Save Attachments…" in the conversation detail. Real-data check (`--spike --export-check`): 5 attachments + 3 Live Photo videos, all hashes match. The folder picker step wasn't driven in the test (system panel); "Add to Photos" not done · [x] 5 Guided deletion (2026-12-04): Checklist tab. "+" on a conversation's suggestion adds its attachments (`CleanupItem`, `~/Library/Application Support/Reclaim/checklist.json`); progress comes from rescanning chat.db (rows gone = deleted); per item: steps, Show Items (thumbnails by date), Open Messages (`sms:` for one-to-one, untested), Storage Settings for large videos, Mark Done / Remove. Checked in the app (add, card, Show Items); deleting in Messages and watching progress not tried yet · [x] 6 Keep Messages calculator (2026-12-04): card in the Messages tab, 30 days / 1 year: attachments and bytes removed, message count (scanner now stores messages per day in the index meta), how much is already in Photos, warning that texts go too. Real data: 1 year → 121.4 GB, 280,104 messages, 54.0 GB in Photos; 30 days → 145.5 GB, 361,676 messages. Toned down (author keeps all messages, 2026-12-04): card collapsed by default; Overview lists the "Keep Messages" lever last with a "Deletes texts too" tag · [x] 7 Verify savings (2026-12-04): "Messages in iCloud" card in the Checklist: Before (set automatically with the first checklist item, or Start Over From Now) vs Now, Apple's figure (typed in; Now is the Overview's field) and Reclaim's measured total, Freed for both (`SavingsBaseline`, `savings-baseline.json`). Checklist totals now count an attachment once across items. Checked in the app
  - [x] **Clean Up Messages flow (2026-12-04, author asked for a guided flow):** replaces the Checklist tab and the "+" buttons. Find (62.3 GB already in Photos) → Review (per conversation, thumbnails, in-Photos selected, large videos not in Photos unselected, mixed checkbox) → Save (only if something selected isn't in Photos: Save to Folder or remove without saving, confirmed) → Remove (one conversation at a time, Open in Messages, live tracking ticks items off and advances, Skip, Finish) → Done (freed + Apple figure card). Queue persisted in checklist.json (kind `selected`). Checked in the app up to the Remove step
  - [x] "Remove for me" / "Select for me": dropped (2026-12-04). Messages' grid has no item identity; System Settings' list (400 largest only) can be read and selected through Accessibility, but driving it hung twice and the author judged it too fragile. Results in docs/research/messages-photos.md §5. Decided: simple guided version
  - [x] **Clean Up Messages, simple version (2026-12-04):** one screen replaces the wizard, checklist and session. Big number: videos already in Photos (47.3 GB, 1,118). Three steps: open Storage settings → delete the rows marked Safe → empty Recently Deleted. Below, a list mirroring System Settings' Messages list (400 largest, same order, names and sizes) marked Safe / Keep / Keep-unsure (same name+size, mixed). Rows drop out live as they're deleted (`MessagesPresence`); "freed since" counts from a starting point. Photos already in Photos (15.5 GB) is a collapsed second pass with the top conversations. No Accessibility needed. Checked in the app. **Wrong route:** the author deleted 47 videos (18.37 GB) via System Settings; they're gone from this Mac but still in iCloud (download works on iPhone). Next: verify deleting inside Messages (conversation → details → Photos → Delete → Recently Deleted) with one video, then rebuild the screen around that route
  - [x] Research (2026-12-04, author unhappy with the flow): `docs/research/messages-photos.md`. Messages and Photos are separate iCloud stores; 62.8 GB is stored twice (47.3 GB of it in 1,118 videos); "Shared with You" items are a separate local library (124 GB here), never counted as "in Photos". Best deletion path: System Settings → Storage → Messages (all conversations, rows with name/size/date) with Reclaim selecting rows and the user pressing Delete. Three checks before building (see the doc)
  - [x] Wording and tracking (2026-12-04): research found deletions from System Settings' Messages list are real, everywhere, permanent deletions (Michael Tsai 2024; this Mac queues them in `sync_deleted_attachments`) that skip Recently Deleted, while devices and Apple's iCloud figure can lag for weeks (Apple: removed from iCloud after 40 days). Step 2 now says it deletes everywhere, for good; step 3 "Empty Recently Deleted" replaced by "Check iCloud": the author enters Apple's Messages figure every few days (`ICloudReadings`, messages-icloud.json, chart, drop since first reading). Counter reads "deleted". First reading 217 GB on 2026-12-04 after deleting 47 videos (18.37 GB)
  - [ ] **To close M2:** the author deletes some attachments in Messages using the Checklist, rescans, and checks progress plus Apple's figure a day later. Task 3 is partly covered (rows say "not on this Mac"; Already in Photos only checks local files)
- [ ] M4 — Best shot: bursts & similar photos
- [ ] **Duplicates (author request 2026-12-04):** find exact and near-duplicate photos/videos to save space. Not scheduled yet; overlaps M4 (similar photos), M2 ("already in Photos" for Messages) and Photos' own Duplicates album (macOS 13+), so first decide what Reclaim adds over it (e.g. near-duplicates, re-saved/edited copies, videos, iCloud savings shown per group, explained picks).
- [ ] M5 — Clutter categories & quick triage
- [ ] M6 — Photo conversions (Live → still, RAW → HEIC, JPEG → HEIC)
- [ ] M7 — Archive to external drive
- [ ] M8 — iCloud quota helpers (Shared Album audit, whole-quota checklist)
- [ ] M9 — Public release

M2 and M3 were swapped after the M1 audit (2026-12-03): video re-encode is the largest lever (~231 GB of 431 GB Photos) and deletes nothing; Messages levers (86 GB large videos, 121 GB older than a year) all need the user to delete in Messages.

### Resume here (updated 2026-12-04, end of session)
- **M2 in progress on `m2-messages` (2026-12-04):** Already-in-Photos engine done and wired into the Messages tab (see Status → M2). Side-by-side preview and conversation triage done and checked. All M2 tasks built (3 partly). To close M2: the author tries a real deletion in Messages with the Checklist (they have 3 items on it for their largest conversation; starting point set 2026-12-04). The author keeps all messages forever: attachment cleanup only. Spike: `--spike --match-photos [--count N | --all]` (private contact sheet of the weakest matches in `~/Library/Caches/Reclaim/spikes/match-sheet/`).
- **Branches:** M1 and M3 merged into `main` locally on 2026-12-04 (merge of `m3-reencode`, which contains `m1-audit`). Nothing pushed. Start M2 on a new branch `m2-messages`.
- **Decided 2026-12-04:** no 720p/SD re-encoding; quality chosen per video. Constant quality (`VideoReencoder.Settings(quality:)`) replaces the bitrate table (comparison in ARCHITECTURE.md → Verified).
- **Done 2026-12-04:** presets Small 0.45 / Balanced 0.50 / High 0.55 in `Encode/ReencodeProfile.swift`; `VideoReencoder.Settings(preset:)`; estimator → ~184 GB (Balanced). Per-video sample-encode estimates are still to do (belongs with the M3 UI).
- **Done 2026-12-04:** timed metadata tracks (with associations) and Dolby Vision RPU are now carried by the encoder (ARCHITECTURE.md → Verified → Carry-over check). 48 tests.
- **Testing decision (author, 2026-12-04):** no separate macOS account. Destructive tests run in the real library on imported copies only, in the "Reclaim Test" album, enforced by `Replace/TestSetGuard` + registry (CLAUDE.md, DEVELOPMENT.md). Import/remove: `--spike --import-test-set` / `--remove-test-set`.
- **Test set imported 2026-12-04:** 8 copies in "Reclaim Test" (registry `~/Library/Application Support/Reclaim/test-set.json`); date/location/favorite/albums verified with `--check-test-set`. Two were created hidden and PhotoKit can't see them (Hidden album lock); the author should unhide or delete `ReclaimTest-2.mov` / `ReclaimTest-8.mov` in Photos.
- **Replace engine works on the test set (2026-12-04):** 6 replacements created and verified (`--spike --replace-test-set`, journal with `--spike --journal`). Originals of the copies are not deleted yet.
- **First full replace (2026-12-04):** author checked the replacements in Photos, confirmed Apple's delete dialog; 6 test copies → Recently Deleted, journal `done`, replacements and real sources verified. `--check-test-set` compares replacements with the real source video.
- **Crash/resume tested 2026-12-04:** all 5 crash points recover (ARCHITECTURE.md → Verified). Test set now: 10 replacements in "Reclaim Test" (registry has 22 entries incl. deleted copies; 2 hidden copies still to unhide/delete by hand).
- **M3 UI first pass done 2026-12-04** (`VideosModel`, `VideosView`, `VideoDetail`). 5 test copies were shrunk from the UI and are "ready"; their originals haven't been removed (left for the author to try "Remove Originals…").
- **Compare/Undo added 2026-12-04.** Undo wasn't run yet (needs the author's click on Apple's dialog).
- **Small M3 gaps done 2026-12-04** (filters/sort, results summary, download reuse). 3 test copies are "Ready" in the app.
- **Trial album set up 2026-12-04 (author OK'd):** the guard also allows videos the author puts in a "Reclaim Trial" album (≤ 25 originals) and their replacements; Shrink Videos lists them. CLAUDE.md and DEVELOPMENT.md updated.
- **Trial run 2026-12-04:** 10 real videos (the author's "Reclaim Trial" album) shrunk from the app and verified; saving 1,003 MB vs 1,116 MB estimated (−10.1%, within 15%). Originals not removed yet: the author checks with Compare, then Remove Originals.
- **M3 closed 2026-12-04** (author: 10 trial videos are enough). Author removes the trial originals in the app when satisfied.
- **Next:** M2 (Messages toolkit) on branch `m2-messages`. Open: raise the "worth it" bar? (one video only reached 0.89.) Polish pass later (strip explanatory subtext). Earlier list: then UI polish (later), filters (age/size/resolution) and a results report; preview reuses its download for the real run (today it downloads twice). Then decide when the guard may be lifted for the real library (release decision).
- **Open:** does turning off Photos' Hidden-album lock make hidden items visible to PhotoKit? (Affects the audit's hidden count.)
- **Open questions:** Messages measures 148 GB vs Apple's 217 GB (~69 GB unexplained; does the iPhone's Messages history go back before 2019?). The author hasn't typed Apple's figures into the Overview yet.
- **Dev tools:** spike modes in `Sources/Reclaim/SpikeView.swift` (`--spike` plus `--calibrate`, `--estimate`, `--index`, `--scan-photos`, `--scan-messages`, `--export`); reports go to `~/Library/Caches/Reclaim/spikes/`. Always launch with `open -n -F`. Tests: 44, run `swift test` with the scratch path from CLAUDE.md (video tests take ~10 s).

### Session log
_Append one line per work session: date, what was done, what's next, open questions._
- 2026-12-03 — Planning, competitor research, scaffold. Next: M1 spikes S1–S4.
- 2026-12-03 — M1 spikes S1–S4 done on the real library (read-only). App bundle moved to ~/Library/Caches/Reclaim/build (codesign vs iCloud). "Reclaim Dev" signing works; FDA persists. Next: M1 task 1 PhotoScanner. Open: the ~25–35 GB Messages gap vs Apple's 217 GB.
- 2026-12-03 — M1 task 1 PhotoScanner done and checked against S1 on the real library (`--spike --scan-photos`). Next: task 2 MessagesScanner.
- 2026-12-03 — M1 task 2 MessagesScanner done. Correction to S2: `total_bytes` already includes Live Photo videos; the extra `.mov` files are local copies (21.7 GB). Messages gap vs Apple is therefore ~69 GB, not 25–35. Next: task 3 IndexStore.
- 2026-12-03 — M1 task 3 IndexStore + AuditIndexer done; checked on real data (full 25.6 s, cache 0.04 s, no-change incremental 0.09 s). Messages stays a full rescan (deletions). Next: task 4 SavingsEstimator.
- 2026-12-03 — M1 task 4 SavingsEstimator + breakdowns done. Biggest levers: video re-encode ~231 GB (M3, needs bitrate calibration), Messages: 86 GB in large videos / 121 GB older than a year (M2). Unknown sizes are all Shared Album items. Next: task 5 UI (onboarding, Overview, Photos, Messages tabs).
- 2026-12-03 — M1 task 5 UI done; the Overview shows real numbers from the cache instantly and refreshes in the background. Checked in the real app. Next: task 6 export (Markdown/CSV), then decide M2 vs M3 with the author. Open: Apple's figures still to be typed in to compare.
- 2026-12-03 — M1 task 6 export done; **M1 complete.** Author chose **M3 next**. Next: M3 step 1 — sample encodes on real videos (read-only: originals downloaded to the cache, encoded to temp, nothing written to Photos) to calibrate the bitrate table; then the replace engine, tested only in the separate "Reclaim Test" macOS account (DEVELOPMENT.md).

- 2026-12-03 — M3 started on `m3-reencode`: downloader, probe, HEVC encoder, PSNR check (44 tests). First calibration on 13 real videos: ~207 GB projected; 720p60 HDR quality too low at 3 Mbps; Dolby Vision and timed-metadata tracks are dropped. Next: tune targets with a source-relative floor and re-run; check the dropped tracks.
- 2026-12-04 — Author: skip 720p/SD; quality picked per video. Added constant-quality mode + SSIM (46 tests); comparison on 8 4K/1080p videos: CQ 0.45 smaller (0.31) and better (worst 34 dB) than the table (0.35, worst 28 dB); CQ 0.55 ≈ 116 GB at worst 39 dB; ≥ 0.65 doesn't shrink. Parallel encodes: no gain. Finer sweep: 0.45 ≈ 210 GB (worst 34 dB), 0.50 ≈ 184 GB (36 dB), 0.55 ≈ 116 GB (39 dB); quality values are quantized. Author confirmed presets Small 0.45 / Balanced 0.50 / High 0.55; encoder + estimator switched (47 tests); estimate now ~184 GB from 1,406 4K/1080p videos. Then: encoder now carries timed metadata tracks (with associations) and Dolby Vision RPU; verified on 8 real clips + unit test (48 tests). Testing switched to guarded copies in "Reclaim Test" (no separate account); 8 copies imported and checked; PhotoKit can't see hidden items (likely the Hidden-album lock). Then: replace journal + engine; first run on 6 test copies all verified (462 → 180 MB, PSNR ≥ 40 dB); author checked them in Photos and confirmed the first deletion: 6 copies → Recently Deleted, 281.9 MB saved, all verified afterwards. 52 tests. Crash/resume test: 5 crash points all recover, no duplicates. M3 UI first pass: Shrink Videos tab (queue, per-video quality, preview/compare, review-then-remove), checked in the app. 53 tests.

---

## 1. Why this exists
Apple shows iCloud usage per app but gives almost no tools to reduce it, which nudges people to buy more storage. Photos and Messages are usually the bulk of it. The author's own account: **Photos ≈ 400 GB, Messages ≈ 217 GB.**

**Positioning: "the accountant for your iCloud bill."** Every action answers two questions: *how many iCloud gigabytes does this return*, and *what exactly would I lose*. Competitors (see research) mostly do "find junk → delete → weekly subscription". None show iCloud-specific savings, none verify metadata when replacing media, none cross-check Messages against Photos, and none explain their best-shot picks. Those are our differentiators.

**Audience:** first the author; then anyone, free on GitHub. Open source matters for trust because we ask for Full Disk Access.

## 2. Principles
1. **Look before you touch.** Every feature starts read-only with a preview of savings and of what will be lost.
2. **Never lose data silently.** Replace = create → verify → journal → delete. Metadata carry-over is verified and reported per item, not assumed.
3. **Honest accounting.** Show estimated iCloud savings per action and in total. Explain Apple's rules correctly (e.g. Recently Deleted does *not* count toward iCloud storage, per Apple Support 108922; it does use local disk).
4. **Explain decisions.** Every auto-pick (best shot, "safe to delete") shows its reasons.
5. **On-device only.** No network calls except iCloud downloads via Apple frameworks. No analytics.
6. **Mac-native and calm.** Keyboard-first, fast, no gamified dark patterns.

## 3. Key platform facts (details in ARCHITECTURE.md)
- PhotoKit (macOS) can enumerate the whole library, read per-resource sizes, create assets, add them to albums, set favorite/hidden/date/location, and delete (with system confirmation → Recently Deleted). It **cannot** shrink an asset in place, write People/faces, or carry over Memories/edit history.
- Messages: readable on Mac via `~/Library/Messages/chat.db` with Full Disk Access. **No safe programmatic deletion** — deleting files or editing the DB doesn't sync to iCloud and can corrupt Messages. Deletion must happen in Messages (conversation → Info → Photos, or System Settings → General → Storage → Messages). No URL scheme opens an existing conversation.
- **Shared Albums are no longer free storage** for albums created on iOS/macOS 27+ (Apple Support 148868, Nov 2026); they count against the *owner* at full resolution, including participants' uploads. Albums created on 26 or earlier keep the old rules (free, 2048 px / 720p). Temporary shared albums are free but expire.
- There is no API for the account's real iCloud usage. We estimate from library data and let the user enter/confirm Apple's figures (Settings → Apple Account → iCloud) to compare before/after.

---

## 4. Milestones

### M1 — Read-only storage audit
**Goal:** a dashboard that shows where the author's 617 GB actually is and estimates what each M2–M8 feature could recover. Changes nothing.

**Spikes first** (record findings in ARCHITECTURE.md → "Verified on this Mac"):
- **S1 PhotoKit sizes:** time a full enumeration of every `PHAsset` + `PHAssetResource` sizes on the real library (expect tens of thousands of assets). Confirm `resource.value(forKey: "fileSize")` works on macOS 27 for iCloud-only (optimized) originals. Confirm counts with `includeAllBurstAssets` / `includeHiddenAssets`.
- **S2 chat.db:** copy `chat.db` (+ `-wal`, `-shm`) to a temp dir and open read-only. Confirm table/column names on macOS 27 (`attachment.total_bytes`, `transfer_state`, `filename`, `mime_type`, `uti`, `is_sticker`, `hide_attachment`; joins via `message_attachment_join`, `chat_message_join`). Key question: **do attachments not downloaded to this Mac still have `total_bytes`?** Compare the sum of `total_bytes` with the 217 GB Apple reports and with the on-disk size of `~/Library/Messages/Attachments`.
- **S3 Full Disk Access UX:** detect whether we have FDA (try to open chat.db; on failure show guidance + button opening `x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`). Confirm FDA persists across rebuilds when signed with the "Reclaim Dev" identity.
- **S4 Contacts:** resolve `handle.id` (phone/email) to names with `CNContactStore`; normalize phone numbers.

**Tasks**
1. `ReclaimCore/Photos/PhotoScanner` — enumerate assets → `AssetRecord` (localIdentifier, mediaType, subtypes, burstIdentifier, burst selection, isFavorite, isHidden, hasAdjustments, creationDate, pixel size, duration, resources [type, UTI, filename, bytes], user-album membership count, source type incl. shared library). Progress + cancellation.
2. `ReclaimCore/Messages/MessagesScanner` — snapshot copy + read-only SQLite → `AttachmentRecord` (rowid, guid, chat, sender handle, isFromMe, date, mime/uti, bytes, path, isOnDisk, isSticker) and `ConversationRecord` (chat identifier, display name, participants, is group, totals).
3. `ReclaimCore/Store/IndexStore` — SQLite cache at `~/Library/Application Support/Reclaim/index.sqlite` so re-opens are instant and later milestones can query it. Rescan incrementally (PhotoKit change history via `PHPhotoLibrary.fetchPersistentChanges(since:)`; Messages by max ROWID).
4. `ReclaimCore/Estimates/SavingsEstimator` — per lever, conservative estimates with the formula shown in UI:
   - Video re-encode: per video, target bitrate by resolution/fps (see ARCHITECTURE.md table) × duration vs current size; exclude skipped types.
   - Unpicked burst frames: sum of non-selected burst frames.
   - Live Photo video component: sum of `.pairedVideo` resources (non-favorites).
   - RAW/ProRAW → HEIC: RAW bytes × ~0.85 saving.
   - JPEG → HEIC: JPEG bytes × ~0.45 saving (validate on a sample in M6).
   - Screenshots: total (deletion candidates, not auto).
   - Messages: by conversation/year/type; "already in Photos" is computed in M2.
5. App UI (`Reclaim/`):
   - Onboarding: explain read-only promise; request Photos access; FDA guidance; optional Contacts.
   - **Overview**: "Your iCloud" header with user-entered Apple figures (Photos / Messages / Backups / other) vs what we measured; a lever list ranked by estimated savings ("Re-encode 2,140 large videos — ~120 GB").
   - **Photos tab**: breakdown by type (video, Live, RAW, screenshots, bursts, slo-mo, Cinematic, spatial, other), by year (bar chart, Swift Charts), largest 200 items grid with sizes; click → reveal in Photos is not possible via API, so show a QuickLook-style preview + details.
   - **Messages tab**: conversations ranked by bytes (name, avatar initials, count, photo/video/other split, date span, % on this Mac), drill into a conversation's largest attachments; by year; by type.
   - Reuse ideas (not code) from DiskTree's treemap if a treemap helps.
6. Export the audit as Markdown/CSV (useful for sharing results in a GitHub issue).

**Done when:** on the author's Mac the audit completes, totals are within ~10% of Apple's figures (or the gap is explained), and the Overview ranks levers by GB. Decide M2 vs M3 order from the numbers.

---

### M2 — Messages toolkit
**Goal:** turn 217 GB of Messages into a short list of decisions, without ever touching Messages data directly.
1. **Conversation triage:** ranked list with "what's in it" (videos/photos/files/stickers by bytes), oldest/newest, and suggested actions.
2. **Already in Photos:** for each image/video attachment on disk, find a match in the Photos library. Pre-filter by date (attachment date ±3 days vs asset creationDate, also EXIF date of the attachment if present), aspect ratio and duration (video); then compare Vision feature prints (`VNGenerateImageFeaturePrintRequest`, distance threshold tuned on a labeled sample) or a perceptual hash. Cache prints in the index. Output: "X GB in this conversation already exists in your library", per-item confidence, and side-by-side preview.
3. **Not downloaded attachments:** if S2 shows sizes exist for non-local attachments, include them in totals and mark "not on this Mac — can't be checked against Photos".
4. **Save before deleting:** export selected conversations' attachments (originals as stored) to a folder/drive: `Conversation Name/YYYY/YYYY-MM-DD HHMM — filename`, set file dates, write a manifest CSV (sender, date, original path, sha256). Optional "Add to Photos" for chosen items (warn: this adds to Photos storage; offer M3/M6 shrink first).
5. **Guided deletion:** generate a checklist in the order of macOS System Settings → General → Storage → Messages (sorted by size) and per-conversation instructions (Messages → conversation → Info → Photos/Files → select → Delete). Mark items done by rescanning chat.db (attachment rows disappear).
6. **"Keep Messages" calculator:** what 1 year / 30 days would remove (bytes and message counts) — information only, with a clear warning that it deletes texts too.
7. **Verify savings:** prompt the user to re-enter Apple's Messages figure after deleting; show before/after.

**Done when:** the author can identify the top conversations, see what's safely duplicated in Photos, archive, and delete via Messages with a progress checklist.

---

### M3 — Replace engine + video re-encoder
**Goal:** shrink oversized videos in place in the library with verified metadata carry-over. Builds the shared **replace engine** used by M6.
1. **Replace engine** (`ReclaimCore/Replace/`), see ARCHITECTURE.md → "Replace engine": download original → transform → verify file → create asset with carried metadata → add to albums → verify new asset → journal → batch delete originals with confirmation. Resumable after crash (journal state machine). Never needs disk space for the whole library: batches of N items, temp files in `~/Library/Caches/Reclaim/work/`, deleted after each batch.
2. **Video encoder:** `AVAssetReader` → `AVAssetWriter` HEVC (hardware), target bitrate by resolution/fps, optional downscale (4K → 1080p for videos older than N years, user setting), keep audio as-is when possible (passthrough), keep HDR (10-bit HEVC, preserve color primaries/transfer/matrix and Dolby Vision/HLG metadata where AVFoundation supports it), copy container metadata (creation date, location ISO6709, make/model). Refuse if output ≥ 90% of input.
3. **Skip list (v1):** slo-mo (`.videoHighFrameRate`), Cinematic, spatial, ProRes/Log, videos with adjustments (edits), Shared Library items not ours, videos < 20 MB. Show them in a "not supported yet" bucket with sizes so we know what's left on the table.
4. **UI:** candidate list with filters (age, size, resolution, codec), per-item estimate, quality preset (Visually lossless / Balanced / Small), sample preview (encode 10 s and compare side by side) before committing, background queue with pause/resume, results report (saved bytes, items skipped and why, metadata carried per item).
5. **Test on a throwaway library first** (DEVELOPMENT.md) including: Live Photo, favorited, hidden, in 2 albums, with location, HDR, edited, iCloud-only original.

**Done when:** a batch of 20 real videos is replaced with every carried field verified, originals in Recently Deleted, journal complete, and measured savings match the estimate within 15%.

---

### M4 — Best shot: bursts & similar photos
**Goal:** collapse "took 12 shots to get one" sequences to the best one or two, with reasons shown.
1. **Grouping**
   - Native bursts: `burstIdentifier`; non-picked frames (`burstSelectionTypes` lacks `.userPick`) are low-risk candidates.
   - Similar sequences: sort by creationDate; chain photos ≤ 10 s apart (setting) into candidate runs; split runs by Vision feature-print distance (sensitivity slider: near-identical ↔ same scene). Also keep groups to one camera/source.
   - Exclude screenshots, and photos already in different user albums from each other (likely intentional).
2. **Scoring** (each 0–1, weighted; weights in one place and tunable):
   - Sharpness: variance of Laplacian on the face region(s), else on the saliency region (`VNGenerateAttentionBasedSaliencyImageRequest`), else whole image.
   - Faces: `VNDetectFaceCaptureQualityRequest` per face (mean, min); eyes open from `VNDetectFaceLandmarksRequest` (eye aspect ratio); penalize faces cut by the frame edge.
   - Aesthetics: `CalculateImageAestheticsScoresRequest.overallScore` (macOS 15+; test on device, not simulator).
   - Exposure: highlight/shadow clipping from the histogram.
   - Library priors (strong): favorited, edited, in a user album, has caption/title, shared — these essentially force "keep".
   - Tiebreakers: higher resolution, HDR, later in sequence.
3. **Reasons:** each pick shows chips: "Sharpest", "All eyes open", "Best faces", "Favorited", "Edited".
4. **Review UI:** one group per screen, keeper(s) highlighted, filmstrip; keys: ←/→ next/prev group, space toggle keep, 1–9 keep top N, ⏎ accept group, z zoom; **side-by-side compare zoomed onto matched faces in sync**; per-group and running "space you'll get back".
5. **Learning:** record overrides; if the user consistently disagrees on a signal, adjust weights locally.
6. **Actions:** default = add rejects to a "Reclaim — Rejects" album (nothing deleted); "Delete rejects" = batch delete with confirmation. Merge into the keeper before deleting: favorite flag, user-album memberships (title/caption via Photos AppleScript only if reliable — see ARCHITECTURE.md).

**Done when:** on a sample of 50 real groups, the author agrees with the top pick ≥ 80% of the time, and every pick shows its reasons.

---

### M5 — Clutter categories & quick triage
1. Categories: screenshots, screen recordings, documents/receipts/whiteboards (`isUtility` from the aesthetics request, plus text detection), blurry/accidental shots (low sharpness + low aesthetics, pocket shots = dark + blur), large videos, old Live Photos.
2. **Quick triage mode:** keyboard-first review by month / "On this day" / category: K keep, D delete, L later, U undo; nothing is deleted until a final batch confirm. Progress shows GB queued.
3. Optional album filing during review (Slidebox-style): number keys add to a pinned album.

### M6 — Photo conversions (uses the M3 replace engine)
1. **Live Photo → still** (non-favorites by default): new asset from the `.photo` resource only.
2. **RAW / ProRAW → HEIC**, RAW+JPEG pairs → keep one. Preserve HDR gain maps (ISO 21496-1) where present.
3. **JPEG → HEIC** for older/imported photos. Validate savings on a sample first; skip if < 20%.
4. Same verification, journaling and skip rules as M3. Optional archive of originals (M7) before delete.

### M7 — Archive to external drive
1. Choose a destination; export originals (+ edited render if edited) with a sidecar JSON per item (all PhotoKit metadata we can read) and file dates set; sha256 manifest; verify by re-reading.
2. Stream in batches from iCloud (no full-library download needed — a gap in PowerPhotos/osxphotos workflows).
3. Then offer to remove the archived items from iCloud (batch delete with confirmation). Keep the manifest so items can be re-imported later (also compatible with `osxphotos import` sidecars where practical).
4. Same for Messages attachments (M2 export already does most of this).

### M8 — iCloud quota helpers
1. **Shared Album audit:** list owned shared albums, detect post-27 albums (if PhotoKit exposes creation info; else heuristics/user input), bytes they cost including participants' uploads.
2. **Whole-quota checklist:** Backups (old devices), iCloud Drive (→ DiskTree), Mail, contact posters (count since v26), Recently Deleted explanation; deep links into System Settings where they exist.
3. Before/after tracker from the user-entered Apple figures, with history.

### M9 — Public release
README with screenshots, GitHub Pages site (`docs/` is used for project docs — put the site in `site/` or a `gh-pages` branch), `release.sh` (universal build + zip, like DiskTree), AGENTS.md install instructions, privacy statement. Decide on notarization (needs a paid Apple Developer account; otherwise ship ad-hoc signed like DiskTree and document the Gatekeeper step).

---

## 5. Later / ideas
- iPhone companion (shared `ReclaimCore`) for swipe triage and best-shot review on the couch.
- Android Motion Photo → Live Photo conversion.
- Menu-bar progress for long encodes.
- "Storage forecast": at the current growth rate, when you'll hit your plan limit.

## 6. Open questions
- ~~Exact chat.db behavior for non-downloaded attachments (S2).~~ Answered: they keep `total_bytes`.
- Messages: ~69 GB between `total_bytes` (148 GB) and Apple's 217 GB. Ask: does Messages history on the iPhone go back before 2019?
- ~~Photos: 2,703 iCloud-only resources report `fileSize` 0.~~ All are Shared Album items; own library sizes are complete.
- Can PhotoKit tell when a shared album was created (for M8)? Probably not.
- Are captions/titles writable reliably via Photos AppleScript on macOS 27? osxphotos says AppleScript metadata writes are unreliable — test in M4.
- Do legacy (pre-27) shared albums stay exempt after the owner upgrades? Apple doesn't say.
