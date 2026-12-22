# Reclaim — architecture & platform notes

Facts marked **(verify)** come from documentation, research or memory and haven't been confirmed on macOS 27 yet. When a spike confirms or corrects one, move it to "Verified on this Mac" at the bottom with the date.

## Modules
```
Reclaim/Sources/
  ReclaimCore/            (no SwiftUI)
    Photos/               PhotoScanner, AssetRecord, PhotoLibraryAccess
    Messages/             MessagesScanner, ChatDBSnapshot, AttachmentRecord, ConversationRecord
    Store/                IndexStore (SQLite3), Journal
    Estimates/            SavingsEstimator, BitrateTable
    Similarity/           FeaturePrints, Grouping, ShotScorer          (M2, M4)
    Replace/              ReplaceEngine, MetadataCarrier, Verifier     (M3)
    Encode/               VideoReencoder, ImageConverter               (M3, M6)
    Archive/              Exporter, Manifest                           (M2, M7)
  Reclaim/                SwiftUI app: App, Onboarding, Overview, PhotosView, MessagesView, ...
```
Concurrency: scanners and encoders are actors or `Sendable` services running off the main actor; they publish progress via `AsyncStream`. View models are `@MainActor @Observable`. All long work is cancellable.
- A stream read from a cancelled task just ends: `for try await` returns no error. Scanners therefore end with an explicit `.finished` event, and a consumer that never saw it must treat the scan as cancelled, not as "library empty". View models own scan tasks; don't tie a scan to a view's `.task` (one spike run came back empty that way, 2026-12-03).

Persistent data lives in `~/Library/Application Support/Reclaim/` (`index.sqlite`, `journal.sqlite`). Temp media goes in `~/Library/Caches/Reclaim/work/` and is deleted per batch. Nothing goes in the repo or iCloud Drive.

## Photos (PhotoKit on macOS)
- Access: `PHPhotoLibrary.requestAuthorization(for: .readWrite)`. PhotoKit only sees the **System Photo Library**.
- **Any PhotoKit read before access is decided shows the system prompt** (fetching assets or albums, image requests), not only `requestAuthorization` (2026-12-07). Reclaim asks only from its own Allow button, so every read path checks `PhotoLibraryAccess.isGranted` first: thumbnails, `TestSetGuard`'s album lookups, `PhotoAlbums`, and the Videos/Similar/Clutter loads. `authorizationStatus` itself never prompts. The release and dev builds share a bundle ID, so they share TCC grants and UserDefaults (`onboardingDone`, Messages folder bookmarks).
- Enumerate: `PHAsset.fetchAssets(with: options)` with `includeAllBurstAssets = true`, `includeHiddenAssets = true`. Set `includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]` explicitly: the default leaves out Shared Album (`.typeCloudShared`) items. Count and report Shared Album items separately (see Verified, S1). How Shared *Library* items show up is still unknown (none seen on this Mac).
- Per-asset resources: `PHAssetResource.assetResources(for:)` → `.type` (`.photo`, `.video`, `.pairedVideo` (Live Photo), `.fullSizePhoto`/`.fullSizeVideo` (edited renders), `.alternatePhoto` (RAW+JPEG), `.adjustmentData`, …), `uniformTypeIdentifier`, `originalFilename`.
- Size: `resource.value(forKey: "fileSize")` — undocumented KVC key, wrapped in `ResourceSize.bytes(of:)`. Works for iCloud-only originals of the own library; Shared Album resources often report 0 (see Verified, S1), so treat 0 as "unknown", not "empty".
- On this Mac or not: undocumented `isLocallyAvailable` getter (KVC key `locallyAvailable`), wrapped in `ResourceSize.isLocal(_:)`. Also present: `isInCloud`, `dataSize`.
- Useful properties: `mediaType`, `mediaSubtypes` (`.photoLive`, `.photoScreenshot`, `.photoHDR`, `.videoHighFrameRate` (slo-mo), `.videoTimelapse`, `.videoCinematic`, `.spatialMedia`), `burstIdentifier`, `representsBurst`, `burstSelectionTypes` (`.autoPick`, `.userPick`), `isFavorite`, `isHidden`, `hasAdjustments`, `creationDate`, `location`, `pixelWidth/Height`, `duration`, `sourceType`.
- Album membership: `PHAssetCollection.fetchAssetCollectionsContainingAsset(_:with: .album, options:)` — expensive per asset; for the scan, instead iterate user albums once and build an asset→albums map.
- Download originals: `PHAssetResourceManager.default().writeData(for:toFile:options:)` with `isNetworkAccessAllowed = true` and a `progressHandler`. On an "Optimize Mac Storage" library most originals are iCloud-only.
- Create: `PHAssetCreationRequest.forAsset()` + `addResource(with: .photo/.video/.pairedVideo, fileURL:, options:)`; set `creationDate`, `location`, `isFavorite`, `isHidden`. Add to albums with `PHAssetCollectionChangeRequest(for: album)?.addAssets(...)` using the placeholder.
- Delete: `PHAssetChangeRequest.deleteAssets(_:)` inside `performChanges` → macOS shows a system confirmation per call; items go to Recently Deleted (30 days). Batch (e.g. ≤ 500 per call).
- Can't shrink in place: content editing (`PHContentEditingOutput`) keeps the original next to the render, which *adds* storage.
- Change tracking for incremental rescans: `PHPhotoLibrary.shared().fetchPersistentChanges(since: token)` (macOS 13+).

### Metadata carry-over matrix (replace engine)
| Field | Carried? | How |
|---|---|---|
| Capture date | ✅ | `creationDate` on the creation request + embedded in file (EXIF / QuickTime `creationdate`) |
| Location | ✅ | `location` on the request + embedded in file |
| Favorite | ✅ | request property (verified on the test set) |
| Hidden | n/a | PhotoKit doesn't return hidden items while the Hidden album is locked (Verified → test set), so they're never candidates |
| User albums (incl. in folders) | ✅ | add the placeholder to each album |
| Live Photo pairing | ✅ | add `.photo` + `.pairedVideo` resources in one request |
| EXIF/camera info in the file | ✅ | ImageIO `CGImageDestination` copying source properties; AVFoundation metadata items for video |
| Title / caption / keywords | ⚠️ | Not in PhotoKit. Photos AppleScript `name`/`description`/`keywords` on media items — osxphotos reports AppleScript metadata writes are unreliable. Test in M4; until then, report "caption may be lost" and skip items that have one if we can detect it. |
| People / named faces | ❌ | Not writable. Photos re-runs face detection on new assets and may re-match named people, not guaranteed. Tell the user. |
| Edits (adjustments) | ❌ | v1 skips edited items (`hasAdjustments`). |
| Memories, Featured, shared-album membership, Shared Library attribution | ❌ | Skip Shared Library items not owned by the user. |

## Replace engine (M3, reused by M6)
Per item, a journal row moves through states; the engine resumes from the journal after a crash or quit:
```
planned → downloaded → transformed → fileVerified → created → assetVerified → [archived] → deleteRequested → done
                                                                                       ↘ failed(reason) / skipped(reason)
```
- **fileVerified**: output plays/decodes (video: `AVURLAsset.load(.isPlayable)`, decode first and last frame; image: decode at full size), duration within 0.1 s, expected dimensions, embedded date/location present, size ≤ 90% of original.
- **assetVerified**: re-fetch the new `PHAsset` and compare: creationDate (exact), location (≤ 1 m), favorite/hidden, album set, duration, Live Photo subtype if applicable.
- **deleteRequested**: originals are deleted in one `performChanges` per batch after all items in the batch are `assetVerified`. If the user cancels the system dialog, both copies remain; the journal shows that and offers to retry or to delete the *new* copies.
- Batches of N items (default 25 videos / 200 photos); temp files deleted after each batch so free disk needed ≈ one batch.

**Queue, pause and cancel (2026-12-21)**
- `ReplaceQueue` holds only the order (in memory); the journal stays the record. `VideosModel` runs one item at a time (`run(itemID:)`), so items can be reordered, removed or added during a run. Videos added to a queue join its batch, so they share one Photos confirmation.
- Pause cancels the task and keeps temp files; the item resumes from its journal state. Cancel does the same, then `ReplaceEngine.cancel` journals `cancelled` (final, no schema change) and deletes the item's work folder and preview.
- The last safe point to stop is just before `creating`. Once Photos is adding the copy, the step finishes and the item ends `assetVerified`: both copies are kept and Undo removes the new one.
- `WorkCleaner.sweep` runs at launch for what a quit or crash left: replace folders of items that no longer need files, and previews and `chatdb-*` snapshots older than 24 h.

## Video re-encoding (M3)
- Pipeline: `AVAssetReader` (decompressed video, passthrough audio where possible) → `AVAssetWriter` HEVC via VideoToolbox (hardware). Rate control is **constant quality** (`AVVideoQualityKey`, no bitrate key); keep frame rate, keep color properties (`AVVideoColorPropertiesKey`), 10-bit for HDR (`kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange`). Copy `asset.metadata` (incl. `com.apple.quicktime.location.ISO6709`, `creationdate`, make/model). Refuse outputs > 90% of the input.
- **Presets** (`ReencodeProfile.Preset`, chosen by the author 2026-12-04 from the sweep in Verified). The user picks a batch default and can override each video:

| Preset | Quality | Measured mean ratio 4K / 1080p | Worst PSNR / SSIM (8 videos) |
|---|---|---|---|
| Small | 0.45 | 0.33 / 0.39 | 34.1 dB / 0.926 |
| Balanced (default) | 0.50 | 0.41 / 0.49 | 35.9 dB / 0.943 |
| High quality | 0.55 | 0.63 / 0.76 | 39.0 dB / 0.969 |

  Library-wide estimates use the mean ratios. Per-video estimates need a short sample encode, because single videos ranged from 0.12 to 0.93. The fixed-bitrate table (`BitrateTable`) is kept only as the spike baseline.
- **4K and 1080p only.** 720p and SD are not re-encoded (visible loss in calibration; 673 videos but only ~10 GB in total).
- Skip in v1: slo-mo, Cinematic, spatial, ProRes/Log, edited, < 20 MB, Shared Library items not owned.

## Messages (chat.db)
- Location: `~/Library/Messages/chat.db` (+ `chat.db-wal`, `chat.db-shm`); attachments under `~/Library/Messages/Attachments/xx/yy/<GUID>/<filename>`. Reading needs the user to pick both folders in an open panel (S3b, `MessagesAccess`); Full Disk Access also works but isn't asked for. App not sandboxed.
- **Read procedure:** copy the three files to a temp dir, open the copy with `sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil)`. Never open the live DB for writing; never modify anything under `~/Library/Messages`.
- Schema (reference: ReagentX/imessage-exporter source; all listed columns confirmed on macOS 27.2, S2):
  - `attachment`: `ROWID, guid, created_date, filename, uti, mime_type, transfer_state, is_outgoing, transfer_name, total_bytes, is_sticker, hide_attachment`
  - `message`: `ROWID, guid, handle_id, is_from_me, date, cache_has_attachments, …`
  - `chat`: `ROWID, guid, chat_identifier, display_name, style` (43 = group, 45 = one-to-one)
  - `handle`: `ROWID, id` (phone/email)
  - joins: `message_attachment_join(message_id, attachment_id)`, `chat_message_join(chat_id, message_id)`, `chat_handle_join(chat_id, handle_id)`
- Main query:
```sql
SELECT a.ROWID, a.guid, a.filename, a.mime_type, a.uti, a.transfer_name, a.total_bytes,
       a.is_sticker, a.hide_attachment, a.transfer_state, a.created_date,
       m.is_from_me, m.handle_id, m.date, c.ROWID, c.chat_identifier, c.display_name, c.style
FROM attachment a
JOIN message_attachment_join maj ON maj.attachment_id = a.ROWID
JOIN message m ON m.ROWID = maj.message_id
JOIN chat_message_join cmj ON cmj.message_id = m.ROWID
JOIN chat c ON c.ROWID = cmj.chat_id;
```
- Dates: since 2001-01-01, nanoseconds on modern macOS (`AppleDate.date(fromChatDB:)`).
- `filename` starts with `~` — expand with the user's home. `isOnDisk` = file exists at that path. Attachments that were never downloaded have `filename` NULL and `transfer_state` 0 but keep `total_bytes`.
- **`total_bytes` is the right size, Live Photos included:** a Live Photo's `.mov` sits next to the `.heic` in the same `<GUID>` folder with no attachment row of its own, but the image row's `total_bytes` already covers both (file + video = `total_bytes` to 0.01%, see MessagesScanner below). Use `total_bytes`; measure on disk only when it is 0. Other unreferenced files in attachment folders (same-size `.mov` copies next to videos, extra `.mov`s, subfolders) are local-disk copies, not iCloud storage: `AttachmentRecord.extraLocalBytes`.
- Rows with `mime_type` NULL and a `dyn.…` UTI, mostly `hide_attachment = 1`, are link-preview payloads (~13.5k rows, ~2.3 GB here). Count them as "link previews", not as media.
- Deletion: only via Messages UI (conversation → Info → Photos/Files) or System Settings → General → Storage → Messages. With Messages in iCloud on, those deletions sync to all devices and can't be undone. **Verified 2026-12-05:** deleting 47 videos (18.37 GB) in System Settings' Messages list dropped Apple's Messages-in-iCloud figure from 217 GB to about 199 GB within a day, so this route frees iCloud space (it doesn't only free local disk). Deleting files in Finder frees only local disk and can leave broken placeholders.
- Opening a conversation: no documented URL for an existing conversation. `imessage://<handle>` / `sms:<handle>` may open a compose window to that person — test on macOS 27; otherwise show copyable instructions.
- Guided deletion (M2): Reclaim keeps a checklist of attachment GUIDs the user plans to delete and counts one as deleted when its row is gone from chat.db on the next scan. Nothing is ever deleted by Reclaim.
- **Messages UI, for "Remove for me" (explored 2026-12-04, macOS 27.2):** Conversation → Show Details (menu) opens a pane with tabs Info / Backgrounds / Photos / Links / Locations (AXButtons). Photos is a grid, newest first, with an Edit button (selection mode), a filter button, a count ("3,923 Photos") and "Download All"; items not on the Mac show a cloud icon. **Grid cells are bare AXImages: no title, description, date or file reference**, so automation can't identify a cell from accessibility data. Telling which cell is which needs a pixel check of the cell (screen capture, so Screen Recording permission) against the attachment's center-square thumbnail; order alone (newest first) is not safe. Background clicks on the conversation header are ignored; the menu bar and the pane's buttons respond to AXPress.
- **Live tracking (M2 Clean Up):** `MessagesPresence.watch` polls chat.db/-wal size+date every 2 s and, on change, reads attachment guids from a fresh snapshot; a guid that's gone has been deleted.
- Names: `CNContactStore` lookup by normalized phone/email (Contacts permission optional).

### Already in Photos (M2, `Messages/PhotosMatch`, `PhotosMatcher`)
- **Candidates** (pure, `PhotosMatch.candidates`): same media kind and shape (aspect within 2%, either orientation; video duration within 0.6 s or 2%), own library only, then any of: identical byte size to the Photos original (anywhere in the library), capture time equal to the second (EXIF `DateTimeOriginal` + `OffsetTimeOriginal`; unzoned EXIF may be off by whole quarter hours up to 14 h; QuickTime creation date is zoned), or within ±3 days of the message date. At most 12 per attachment, strongest evidence first.
- **Decision is a pixel check, not Vision.** Vision feature prints rank well but can't decide: byte-identical files rendered by Photos vs ImageIO came out 0.1–0.3 apart, the same range as other photos of the same moment. `PixelSignature` (32×32 gray, normalized cross-correlation + 64-bit dHash) is bimodal on real data: same picture ≥ 0.995, other photos of the same moment < 0.99.
- Rules (`PhotosMatcher.Rules`): renders at 512 px (at 256 px some identical files fell to 0.99). Image = identical file size and correlation ≥ 0.98, or correlation ≥ 0.995 and dHash ≤ 6 **plus** a 128 px correlation ≥ 0.985 (catches near-identical screenshots with different text: a game score screen scored 0.972 at 128 px; true same-picture pairs with tone differences 0.987+). Video = first frame of the attachment vs first frame of the Photos original when that original is on this Mac (≥ 0.98); otherwise metadata only: identical byte size, or zoned capture time to the second (+ duration + shape). Photos' poster frame is not frame 0, so it can't be used for videos.
- Cache: `~/Library/Caches/Reclaim/matches.sqlite` (attachment facts + signature keyed by path|size; Photos signature keyed by date|size|edited|bytes). Matching reruns every time (cheap), so new library items are picked up.

## Similarity & scoring (M2, M4)
- Feature prints: Vision `GenerateImageFeaturePrintRequest` (new Swift API, macOS 15) or `VNGenerateImageFeaturePrintRequest`; distance via `computeDistance`. Store prints (with Vision revision) in `index.sqlite`; compute on downsized images (request ~512 px thumbnails via `PHImageManager` with `deliveryMode = .highQualityFormat`, network allowed).
- Aesthetics: `CalculateImageAestheticsScoresRequest` → `overallScore` (−1…1), `isUtility` (screenshots/documents). Developers report odd results in the simulator; this is a Mac app so N/A, but sanity-check scores.
- Faces: `VNDetectFaceCaptureQualityRequest` (quality 0…1), `VNDetectFaceLandmarksRequest` (eye openness via eye-contour aspect ratio).
- Sharpness: variance of Laplacian (vImage/Accelerate or Core Image) on face crops / saliency region.
- Messages ↔ Photos matching: pre-filter candidates by date window and aspect ratio before comparing prints; byte hashes rarely match because Messages re-encodes.
- **M4 survey (2026-12-04, `--spike --best-shot-survey`, read-only):** 26 s for the whole library (10,277 photos in runs, 256 px renders, 8 at a time).
  - Bursts are negligible here (8 frames). The lever is *runs*: photos ≤ 10 s apart with the same shape (screenshots out): 2,778 runs, 10,277 photos, 35.3 GB if all but one were removed.
  - Split runs by Vision feature-print distance between neighbours (median 0.31, p90 0.67). Contact sheets: ≤ 0.3 is the same pose; 0.37 is the same moment reframed; 0.6+ is a different subject. **0.4–0.5 is the working range.** Keep-one ceiling: T 0.4 → 25.4 GB (19.2 GB not protected), T 0.5 → 29.6 GB (22.7 GB). Bytes include Live Photo videos. Real savings will be lower (people keep more than one).
  - Pixel correlation (32 px) is no use for splitting runs (neighbours spread 0.19–0.98); it stays the "same picture" test.
  - **Duplicate videos:** byte-identical originals 0.16 GB. Same length (0.1 s) + shape groups many unrelated clips (1,489 videos); the poster-frame signature is cleanly bimodal (36 pairs ≥ 0.99, then nothing until 0.95, 1 pair in 0.90–0.95), giving 13 groups / 34 videos / 0.57 GB. Real duplicates include re-saved copies with a different date (a 2018 clip saved again in 2020, 17.1 vs 18.2 MB). **A matching poster frame is not proof:** 5 ride clips of 12.0 s from one day share their first frame, so the decision also needs a mid-video frame (from a streamed preview; originals are 93% iCloud-only).
- **`SimilarityFinder` (M4 step 1, 2026-12-04):** `Similarity/` — `SimilarRuns` (runs, split at T = 0.45), `DuplicateVideos` (candidates, same-frame test, clusters), `SimilarityStore` (`~/Library/Caches/Reclaim/similarity.sqlite`: print, signature, middle-frame signature per item, keyed by date|size|edited|bytes; dropped on a Vision revision change). Real library: 2,449 photo groups / 8,037 photos / keep-one 27.8 GB; 12 video groups / 31 videos / 0.54 GB. Cold 33 s, cached 0.35 s; 6 items fail to render (not cached, retried each run).
  - Middle frames come from `PhotosVideo.asset(preview: true)` at duration/2 (±0.1 s), only for poster-matched videos (36 pairs → 4 workers, a few seconds). 31 of 36 pairs ≥ 0.998; the 5 below split real non-duplicates (one ride clip, a 2023 pair that only shared a first frame).
  - Hidden items are left out of grouping entirely (never shown in a review grid). The plan's "members in different albums" exclusion needs album IDs per asset, which the index doesn't store (only counts); deferred.
- **`ShotScorer` (M4 step 2, 2026-12-04):** `ShotAnalyzer` measures per photo on a 1024 px render (macOS 15 Swift Vision API): faces ≥ 6% of the image height with landmarks + capture quality, eye opening (smaller eye's height/width), aesthetics, Laplacian variance on the faces / salient region / whole image, clipped highlights and shadows. 8,037 photos in 55–100 s cold, cached in `similarity.sqlite` (`features` table, versioned), 0.5 s warm.
  - `DetectFaceCaptureQualityRequest` returns faces whose boxes aren't bit-identical to the input observations: matching on equality lost ~92% of the scores. Match on the nearest centre.
  - Eye opening on real data: open 0.2–0.45 (median 0.29); looking down and sunglasses 0.12–0.15; a real blink 0.09. Closed = < 0.11 (7 of 5,420 faces). A shot with no face or unreadable eyes is not a blink.
  - Sharpness is only comparable within a scene, so it's scored relative to the group's sharpest shot; other components on their own 0–1 scale (min–max scaling within a group blew 5% differences up to the full range).
  - The person's own choices decide 718 of 2,449 groups (edited is the big one: 1,714 keepers); edited shots win even when a later shot scores higher (by design; the review screen lets them change it). Nothing to remove in 533 groups. Proposed for removal: 3,899 photos, **22.1 GB**; duplicate videos 6 copies, 0.24 GB (8 of 12 groups are favorites/album items on every copy).
  - Contact-sheet review (36 groups): picks look right; near-ties are common (top two within 0.02 → `isCloseCall`), and every scored keeper carries a reason (fallback "Best overall").
- **Author's review (2026-12-04, 50 confirmed groups, sorted by biggest saving so mostly 6–73 shots):** 13 kept whole (not counted), 37 counted, **30 agreed = 81%** (target 80%). Of 7 disagreements, 6 kept Reclaim's pick *plus* 1–2 more, 1 chose another shot: the pick itself is rarely wrong. Every kept-whole and kept-more group is people (posed family/group portraits, toasts, a dinner table), often near-identical (mean neighbour distance 0.18–0.31).
  - Tighter grouping doesn't help: re-splitting the reviewed groups (T 0.35–0.45, optional drift-from-first cap 0.45–0.5, `--spike --similar-check --review-sheets`) explains at most 2 of the 7 kept-more groups and splits 2–16 of the 26 agreed groups. Kept T = 0.45, no drift cap (`maxDrift` exists, unused).
  - "Keep the best two for people" (≥ 3 shots, faces in half of them) was tried and dropped (author, 2026-12-04): against the review it fell from 81% to 51% exact agreement, its second pick matched none of the author's extra shots (they pick extras by expression/composition the scores don't see), and it proposed 3,529 photos / 20.0 GB instead of 3,899 / 22.1 GB. Reclaim suggests one; the person adds more with a click. `--review-sheets` now also rescores the reviewed groups with the current scorer, for any future change.
- **`SimilarRemover` (M4 step 5, 2026-12-04):** a separate journal file, so the video engine never resumes removal items. Order: guard per group → journal `planned` → carry favorite/albums to the first kept photo (one `performChanges`) → re-read and verify → `assetVerified` → guard again → `deleteRequested` → one `deleteAssets` (one system dialog) → `done` when the item is gone, `skipped` on cancel. Album carry excludes "Reclaim Test"/"Reclaim Trial"; "Reclaim Test B" stands in for a real album (same rule as the video flow).
  - **Quitting the app does not cancel a pending deletion:** after `performChanges { deleteAssets }` has put up the system dialog, killing the process leaves the dialog up and confirming it still deletes (2026-12-04, the first `--remove-test-set` run). The index also doesn't show it until the next incremental scan, so never check a deletion against the index right after; ask PhotoKit (`--check-test-set`).
  - Test copies for similar photos must not share the source's date (they'd join the real group and the carry-over would touch a real photo; the guard refuses). Copies are dated 50 years back. Video copies still join the real video's duplicate group (matching ignores dates); such mixed groups are never removable.

## Index store
`IndexStore` (SQLite, `~/Library/Application Support/Reclaim/index.sqlite`) is a cache: `PRAGMA user_version` holds the schema version, and on a mismatch every table is dropped and the next scan refills it. `AuditIndexer` drives it:
- **Photos:** full scan the first time, storing the archived `PHPersistentChangeToken` taken *before* the scan. Afterwards `fetchPersistentChanges(since:)` gives inserted/updated/deleted asset IDs; changed assets are re-read and upserted. Album membership is rebuilt every time (0.1 s) and all `album_count`s rewritten, because adding an asset to an album may not mark the asset changed. `persistentChangeTokenExpired` / `persistentChangeDetailsUnavailable` → full scan.
- **Messages:** always a full rescan (5.5 s here). Incremental by max ROWID would miss deletions, and M2's guided deletion needs to see them.
- Conversation totals aren't stored; they're recomputed from the attachments on load.

Planned tables for later milestones (sketch):
```
assets(local_id PK, media_type, subtypes, source_type, burst_id, burst_sel, favorite, hidden, edited,
       created, lat, lon, w, h, duration, bytes_total, bytes_original, bytes_paired_video, bytes_raw,
       primary_uti, album_count, scanned_at)
asset_resources(local_id, type, uti, filename, bytes)
conversations(chat_rowid PK, identifier, display_name, is_group, participant_count)
attachments(rowid PK, guid, chat_rowid, is_from_me, handle, date, mime, uti, bytes, path, on_disk, is_sticker)
feature_prints(kind, owner_id, revision, data, PRIMARY KEY(kind, owner_id))
matches(attachment_rowid, local_id, distance, confidence)
journal(id PK, batch, op, old_local_id, new_local_id, state, reason, bytes_before, bytes_after, carried_json, updated_at)
user_quota_snapshots(taken_at, photos_gb, messages_gb, backups_gb, other_gb, plan_gb)
```

## Apple rules we rely on (Dec 2026)
- Recently Deleted items do **not** count toward iCloud storage (Apple Support 108922); they use local disk until purged.
- Shared Albums created on v27+ count against the owner at full resolution (incl. participants' uploads); albums created on ≤ v26 are free but downsized (2048 px, 720p/15 min, 5,000 items, 200 albums); temporary shared albums are free (Apple Support 148868).
- Contact photos/posters count toward iCloud storage from v26 (Apple Support 108922).
- "Optimize Storage" only affects local disk, never the iCloud quota.

## iCloud quota (2026-12-05)
- No public API gives iCloud usage or the plan size. `/usr/bin/brctl quota` (Apple's CloudDocs tool, no special permission, ~0.2 s) prints the account's **free** space: `1160571429980 bytes of quota remaining in personal account`. `ICloudQuota` (ReclaimCore) runs it read-only with a timeout and parses that line; Home shows it at once and, with the per-app figures typed in but no plan picked, uses used + free as the plan size.
- **Automatic estimate (2026-12-05, author: no manual entry on Home):** `ICloudUsage` picks the smallest iCloud+ plan (5 GB, 50 GB, 200 GB, 2 TB, 6 TB, 12 TB) that holds free space + Reclaim's measured Photos and Messages, then used = plan − free and everything else = used − Photos − Messages. Real data: 2 TB plan, ~839 GB used, 1.16 TB free (Photos 429 GB, Messages 130 GB, other 281 GB). An estimate: Reclaim's Messages figure runs below Apple's, and family-shared plans or Photos kept off iCloud would skew the plan guess. Nothing is typed in any more: the Settings iCloud tab, the Check iCloud sheet and the typed-readings store (`ICloudReadings`) were removed 2026-12-05 (messages-icloud.json is left on disk, unused).
- **Free space log (2026-12-05):** `FreeSpaceLog` notes `brctl quota` free space once a day (free-space.json); Clean Up Messages step 3 shows the gain since the first note and History charts it. Replaces typing Apple's Messages figure; the "Check iCloud" sheet and menu item are gone. It's the whole account's free space, so photos taken meanwhile count against it, and the log starts empty (no backfill from the old typed 217 → 199 GB readings, which stay in messages-icloud.json and Settings).
- brctl doesn't give the per-app breakdown (Photos, Messages, Backups). Untested: iCloud signed out or iCloud Drive turned off (expected: no such line → nil → Home falls back to "Add your iCloud numbers").

## Verified on this Mac
_(macOS 27.2.1, Xcode 27.0, Swift 6.4 — add findings with dates)_
- 2026-12-03: scaffold builds with SwiftPM; Swift Testing works via `swift test`.
- 2026-12-03: codesign fails on an app bundle inside iCloud Drive (iCloud re-adds `com.apple.FinderInfo` to bundle folders), so `build.sh` puts the bundle in `~/Library/Caches/Reclaim/build/`.
- 2026-12-03: `open Reclaim.app --args --spike` dropped the arguments once (the app opened in normal mode); `open -n -F … --args …` passes them reliably.

**S1 — PhotoKit sizes (2026-12-03, real library)**
- Counts: 19,317 with default options; 19,323 with `includeAllBurstAssets` + `includeHiddenAssets` (+6 burst frames, 0 hidden); 21,178 when `includeAssetSourceTypes` also adds `.typeCloudShared` (+1,855 Shared Album items, 3.46 GB). No `.typeiTunesSynced` items.
- Speed: `fetchAssets` is lazy (~0 s). Walking every asset's `assetResources` + `fileSize` + `isLocallyAvailable` takes **~26 s for 21k assets (~800 assets/s)**, single thread. Fine for a full scan; incremental rescans are still worth it.
- `fileSize` is present on every resource (40,086), **including iCloud-only originals** (325 GB of iCloud-only video has sizes). 2,703 resources report 0 bytes (1,600 photo, 969 pairedVideo, 134 video): all of them iCloud-only, and **all of them in Shared Album items** (found 2026-12-03 from the index). Every resource of the user's own library has a size. Treat 0 as unknown; Shared Album totals are therefore a lower bound.
- Library total: own library (`.typeUserLibrary`) **430.7 GB** across all resources vs Apple's ≈400 GB (+8%, within the 10% target). Includes edited renders (`fullSize*`, 17.7 GB) and before any estimate for the 0-byte resources. Shared Album items: 3.46 GB.
- Split: video 356.5 GB (2,549 items; the `.video` resource alone is 344.7 GB, 93% of it iCloud-only), images 77.6 GB. Live Photo paired videos 35.6 GB. Edited items 2,948.
- Subtypes: Live 10,434 (57.7 GB incl. stills), Cinematic 63 (6.7 GB), slo-mo 41 (2.0 GB), screen recordings 18 (1.6 GB), screenshots 343 (1.0 GB), spatial 2. Only 8 burst frames and no RAW to speak of (4 `alternatePhoto`), so M4 bursts and M6 RAW are small levers here.
- Unknown resource types seen: raw values 16 (2,025, tiny) and 110 (6, tiny). Ignore them in totals except bytes.

**PhotoScanner (M1 task 1, 2026-12-03)**
- Real scan matches S1 exactly: 21,178 records, 434.13 GB known, 2,703 resources with unknown size. Full scan ~30 s.
- User-album map: 52 regular albums (folders included) walked in 0.1 s; 2,113 assets in ≥ 1 album, 208 in ≥ 2. Assets protected from auto-selection (favorite/hidden/edited/in an album): 5,026.
- Cancellation: breaking out after the first batch stops the scan within ~0.8 s.
- Resource kinds 16 and 110 are undocumented; kept as `.other(raw)`.

**M3 calibration, first pass (2026-12-03)** — 13 real videos (40–500 MB, spread over years and resolution classes), balanced preset with the real frame rate; originals copied to the work folder, encoded, deleted. Nothing written to Photos.
- Encoder works on real iPhone files: HEVC 8/10-bit, HDR (HLG) kept as 10-bit with its color tags, audio passthrough. Hardware encode is fast: a 216 MB 4K60 clip in 11 s.
- Frame rates: 10 of 13 samples are 60 fps (iPhone default here), so the estimator's 60 fps assumption is mostly right.
- Size: 4K mean ratio 0.35 (output/input), 1080p 0.34, 720p 0.15, SD 0.81. Projected onto all candidates: **~207 GB** vs the estimator's 231 GB (−10%).
- **Quality is uneven** (PSNR of luma, tone-mapped for HDR; ~40+ dB is near-transparent, < 30 dB shows artifacts): 4K 35–44 dB; 1080p 31–43 dB; **720p60 HDR at 3 Mbps 23–32 dB — too low.** Lowest results come with ratios ≤ 0.2, i.e. when the target is far below the source bitrate. The table needs higher 720p/1080p60 targets (HDR in particular) and/or a floor relative to the source bitrate before M3 uses it. Side-by-side stills: `~/Library/Caches/Reclaim/calibration/`.
- Dropped by the first-pass encoder: **Dolby Vision metadata** (3 of 13; the HLG base layer stays), **timed metadata tracks** (`meta`, 3–5 per iPhone clip) and a `text` track on one older file. *Fixed 2026-12-04, see "Carry-over check" below; `text` tracks are still dropped and reported.*
- Test-fixture lesson: an `AVAssetWriter` with audio and video must be fed with `requestMediaDataWhenReady` per track (or interleaved carefully); writing all video, then all audio, deadlocks after ~1 s of media.

**M3 encoder comparison (2026-12-04)**: fixed bitrate (the table) vs VideoToolbox constant quality on the 8 4K/1080p calibration videos (`--spike --compare-encoders`, `Spikes/EncoderComparison.swift`). Quality is now measured at up to 1920 px, which is stricter than the first pass's 960 px, plus SSIM. Originals are kept in `~/Library/Caches/Reclaim/work/compare-originals`; stills are in `~/Library/Caches/Reclaim/calibration/compare/`.
- **Constant quality works through `AVAssetWriter`**: set `AVVideoQualityKey` (0…1) in the compression properties and leave out `AVVideoAverageBitRateKey`. `canApply(outputSettings:)` accepts it for HEVC Main/Main10 on M4 Max, and file size follows the quality value.
- **At 1920 px the current table is worse than the first pass suggested**: worst PSNR 27.6 dB and worst SSIM 0.836, with total ratio 0.35. At the stricter measurement, several 4K/1080p encodes fall below 30 dB.
- **Constant quality beats the table on both size and quality.** At CQ 0.45 the output is smaller (ratio 0.31) and the worst case is far better (PSNR 34.1, SSIM 0.917). It adapts to content: high-bitrate HDR sources shrink to 0.12–0.26 while busy clips keep more (0.45–0.60). Projected saving is ~206 GB at CQ 0.45 and ~116 GB at CQ 0.55 (worst PSNR 39.0, SSIM 0.969).
- **The useful range is narrow.** CQ 0.65 is about the size of the original (ratio 1.04) and CQ 0.75 is far larger, because iPhone originals already are high-quality HEVC. Presets should sit between ~0.45 and ~0.58. Sizes are no longer predictable from a table, so per-video estimates need a short sample encode, and the 0.9 refusal rule skips videos that would not shrink.
- **Speed doesn't depend on the setting**: every mode encodes at the same speed, ~1.8–1.9× realtime for 4K60, ~3–4× for 4K30/1080p60 HDR and ~5–6× for 1080p (decode + 10-bit transfer included).
- **Running encodes in parallel doesn't help.** All 8 at CQ 0.65 took 69 s one at a time, 64 s two at a time and 72 s three at a time. The pipeline is already saturated, so one encode at a time is enough; downloads can still overlap encodes.
- Not tried: software x265/AV1 (ruled out: no dependencies, no AV1 hardware encoder, and many times slower).
- **Finer sweep (2026-12-04, `--compare-encoders --sweep`)**, same 8 videos:

| CQ | Total ratio | Worst PSNR | Worst SSIM | Mean SSIM | Projected saving |
|---|---|---|---|---|---|
| 0.450 | 0.31 | 34.1 | 0.926 | 0.959 | ~210 GB |
| 0.475 / 0.500 | 0.39 | 35.9 | 0.943 | 0.969 | ~184 GB |
| 0.525 | 0.55 | 37.8 | 0.963 | 0.978 | ~140 GB |
| 0.550 | 0.63 | 39.0 | 0.969 | 0.981 | ~116 GB |
| 0.575 | 0.71 | 40.0 | 0.974 | 0.984 | ~93 GB |

  - **The quality value is quantized.** 0.475 and 0.500 gave byte-identical results on all 8 videos, so the encoder maps the value onto coarse internal steps. Presets must be tested values, not interpolated ones.
  - **Results can vary between runs.** Sample 1 at CQ 0.45 gave ratio 0.60 / 34.2 dB in the first run and 0.54 / 35.6 dB in the sweep; the other 7 were identical. Verify each output, don't assume it.
  - Presets chosen: Small 0.45, Balanced 0.50, High 0.55 (author, 2026-12-04).

**Carry-over check (2026-12-04, `--spike --carryover`, `Spikes/CarryOverCheck.swift`)**: Balanced encodes of the 8 cached originals, compared track by track. Outputs are kept in `~/Library/Caches/Reclaim/work/carryover/`.
- **What iPhone clips carry** (`mebx` timed metadata tracks, all associated with the video track): `video-orientation` (orientation changes while recording, `cdsc`/`cdep`); `detected-face` (bounds, face-id, roll/yaw angles from the camera, `cdsc`/`cdep`); `live-photo-info` (one sample per frame, `cdsc`/`cdep`; undocumented camera data); `scene-illuminance` (one per frame, `rndr` association, i.e. used at render time, probably for HDR display adaptation); `segment-identifier` (no association). Older and third-party files have none.
- **Timecode tracks** (`tmcd`, from cameras and editing apps; first seen 2026-12-07 on a 4.18 GB 4K clip in the author's library): one sample with the start frame number, referenced by the video track's `tmcd` association. Carried as passthrough with that association since 2026-12-07; left out of 10-second preview samples. Before that the file check refused such clips ("would drop tracks [tmcd]").
- **All of them are now carried**: passthrough `AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint:)`, plus `addTrackAssociation(withTrackOf: videoIn, type:)` for each association that points at the video track. Same tracks, same sample counts and same associations in all 8 outputs; container metadata keys and values identical (5–7 keys, including location accuracy, `full-frame-rate-playback-intent`, `action-video.stabilization-strength`).
- **Dolby Vision is now kept.** The decoder already attaches `DolbyVisionRPUData` to every decoded frame (`kVTDecompressionPropertyKey_PropagatePerFrameHDRDisplayMetadata` defaults to true). Setting `kVTCompressionPropertyKey_PreserveDynamicHDRMetadata` = true (with `HDRMetadataInsertionMode` = Auto) in the compression properties writes it back. The outputs have a `dvvC` atom (profile 8, base-layer compatibility 4 = HLG) and RPU data on every frame checked (120/120), like the originals. The DV level can come out lower (10 → 9); that reflects the lower bitrate, and the profile is the same. `AmbientViewingEnvironment` is also kept.
- `VideoReencoder.Result.droppedDolbyVision` now comes from probing the output, and `droppedTracks` lists only what was really left out. Still unverified: how Photos treats the new file once it's imported (HDR badge, playback); that's for the replace-engine test in the test account.

**Test set import (2026-12-04, `--spike --import-test-set` / `--check-test-set`)**: 8 copies (first 12 s, passthrough) added as new items, ~523 MB. Tracks, Dolby Vision and container metadata are the same as in the source. Re-fetched: creation date identical to the source; location 0.0 m off; favorite and both album memberships as requested; one resource each, with our filename. Sources unchanged.
- **Hidden items are invisible to PhotoKit here.** The 2 copies created with `isHidden = true` were created (placeholder returned), but they aren't returned by `fetchAssets(withLocalIdentifiers:)`, by album fetches or by a full video fetch, even with `includeHiddenAssets = true`. Probable cause: the Hidden album is locked (Photos → Settings → "Use Touch ID or password", on by default since macOS 14). That would also explain S1's "0 hidden". Consequences: the audit can't count hidden items while locked, and the replace engine can't see them, so they're skipped by construction. The test set no longer makes hidden copies, and the 2 existing ones must be unhidden or deleted by hand in Photos (Hidden album, `ReclaimTest-2.mov` and `ReclaimTest-8.mov`). Unconfirmed: whether turning the lock off makes them visible.

**Replace engine, first run (2026-12-04, `--spike --replace-test-set`)**: 6 visible test copies at Balanced, journal at `~/Library/Application Support/Reclaim/journal.sqlite`. All 6 reached `assetVerified`; nothing deleted yet. 462 MB → 180 MB (ratios 0.19–0.72). File check (960 px, 4 frames): PSNR min 40.0–44.7 dB, SSIM min ≥ 0.975. Asset check: creation date exact, location 0.0 m, favorite, 1–2 albums, duration, pixel size, and stored bytes equal to the encoded file's.
- `PHAssetCollection.fetchAssetCollectionsContainingAsset(_:with:options:)` is `fetchAssetCollectionsContaining(_:with:options:)` in Swift on this SDK.
- **First deletion (2026-12-04, `--spike --delete-replaced`, author confirmed Apple's dialog):** one `deleteAssets` call for the 6 verified originals (test copies); all 6 journaled `deleteRequested` → `done`, 281.9 MB saved. Re-check afterwards: the copies are gone, the 6 replacements are intact (date equal to the real source video, location 0.0 m, favorite and both albums as before), and all 8 real source videos are untouched.
- **Crash/resume test (2026-12-04)**: 4 fresh copies, with the process ended by `exit` at each `ReplaceEngine.CrashPoint` (dev only, `--crash-at <point>`), then re-run:
  - `afterDownload` → resumed from `downloaded` (encode, check, create).
  - `afterCreate` (item created, journal still `creating`) → `findCreated` found it by date + filename, journaled `created` "recovered after interruption", verified it. No second copy was made.
  - `beforeCreate` (journal `creating`, nothing created) → back to `fileVerified` "creation was interrupted; retrying", created once.
  - `beforeDelete` (journal `deleteRequested`, originals present) → next delete call resolved it to `assetVerified` "original still present", then deleted normally.
  - `afterDelete` (originals deleted, journal `deleteRequested`) → next call resolved all 4 to `done` without a second dialog.
  - Afterwards: exactly one replacement per copy (no orphan items with the same date and filename), replacements intact, real sources untouched. One fix came out of it: work files weren't cleaned after a recovered creation.
- Spike runs leave the app window open; scripts must wait for the report file, not for the process to exit (`open -W`), except after a simulated crash.
- `ResourceSize.bytes` on a just-created asset already reports the stored size, and it equals our file's size, so Photos stores the file as given (no re-encode on import).

**HDR playback in our own player (2026-12-04)**: the author saw the 10-second preview washed out on *both* sides (an HDR OLED display), so it was the player, not the encode. On this SDK `CALayer.preferredDynamicRange` defaults to standard (SDR). The compare view now hosts a bare `AVPlayerLayer` with `preferredDynamicRange = .high` (macOS 26+, `wantsExtendedDynamicRangeContent` before that) instead of `AVPlayerView` inside SwiftUI clipping. Author confirmed on the HDR display (2026-12-04) that it now looks right. A later "still washed out" report turned out to be the external monitor's own settings, not Reclaim.
- Two players started with plain `play()` drifted apart in the 10-second preview (the 4K original takes longer to start decoding than the small sample). They now `preroll(atRate:)` both and start together with `setRate(_:time:atHostTime:)` on a shared host-clock time.
- Journal states added: `reverting` / `reverted` (Undo). Stored as text, so no schema change.

**Trial run on real videos (2026-12-04, "Reclaim Trial" album, 10 videos chosen by the author, Balanced, from the app):** all 10 reached `assetVerified` (date exact, location 0.0 m or none, favorite, 1–2 albums, duration, size, stored bytes). 1,955 MB → 952 MB: **1,003 MB saved vs 1,116 MB estimated (−10.1%, inside the 15% target)**. Per video the ratio ranged from 0.17 to 0.89, so the class-mean estimate is only good in aggregate. Quality (960 px, 4 frames): PSNR min 40.3–46.3 dB, SSIM min ≥ 0.965. One 1080p clip (155 s) only went to 0.89, just under the 0.9 refusal line: a higher "worth it" bar (e.g. ≥ 25% saved) may be worth adding.

**App UI (M1 task 5, 2026-12-03)**
- SwiftUI `.inspector` next to a `Table` inside `NavigationSplitView` → `VSplitView` was squeezed to a sliver even with `inspectorColumnWidth`; the app uses its own fixed-width `DetailColumn` instead.
- `PHImageManager` thumbnails (high quality, network allowed, 240 px) for the 200 largest items load quickly; QuickLook thumbnails work for Messages attachments on disk (with FDA).
- `open -n -F` gives a fresh window; the window grows to the content's minimum (1100 × 700).

**SavingsEstimator (M1 task 4, 2026-12-03)** — on the cached index, own library only:
| Lever | Estimate | From | Main exclusions |
|---|---|---|---|
| Re-encode videos (M3) | ~231 GB | 1,421 videos, 316 GB | edited 78 (19.1 GB), Cinematic 63 (6.7 GB), < 20 MB 702 (6.0 GB), already efficient 77, slo-mo 41 |
| Keep Messages 1 year (M2) | ~121 GB | 33,459 attachments | deletes texts too |
| Large Messages videos ≥ 10 MB (M2) | ~86 GB | 1,554 videos | |
| Live Photos → stills (M6) | ~33 GB | 8,953 | edited 347, favorites 108 |
| JPEG → HEIC (M6) | ~1.8 GB | 2,010 | |
| Screenshots (M5) | ~0.75 GB | 271 | protected 72 |
| RAW → HEIC (M6) | ~0.09 GB | 5 | |
| Burst frames (M4) | ~0.02 GB | 6 | |
- The video estimate (73% of the candidates' bytes) rests on the unverified bitrate table and a 60 fps assumption (PhotoKit has no frame rate). M3's sample encodes must calibrate it before it is trusted.
- Levers overlap (e.g. a Messages video can be both "large" and "older than a year"); the UI must not add them up.
- Photos by year: 2025 is the biggest year (105.7 GB), then 2023 (70.8 GB). 375 MB is dated 1947 (scans with wrong dates).

**IndexStore (M1 task 3, 2026-12-03)**
- Real data: full Photos scan into the index 25.6 s; Messages scan + store 5.4 s; loading everything back from the cache 0.04 s (21,178 assets, 40,971 attachments, 2,081 chats); totals identical to the scans. `index.sqlite` is 21.7 MB.
- Incremental Photos refresh with no changes: 0.09 s, 0 changes. Not yet exercised with real changes (we don't modify the library; iCloud sync activity will show up in later runs).

**MessagesScanner (M1 task 2, 2026-12-03)**
- Full scan of the real data (snapshot, read, measure 41k attachments on disk) takes ~5.5 s.
- `total_bytes` vs disk: for the 39,948 attachments on this Mac, `total_bytes` sums to 137.46 GB and file + Live Photo video (largest `.mov` directly beside an image) to 137.47 GB. The 4,385 images with such a `.mov` are the ~4,383 rows S2 found with file size ≠ `total_bytes`. So `total_bytes` includes the Live Photo video.
- Next to 859 video attachments sits another `.mov`, 822 of them the same size as the video: copies. With extra `.mov`s and subfolders next to images, that is 21.7 GB of local-only copies (`extraLocalBytes`), not counted toward iCloud.
- Kinds: video 94.2 GB (3,324), image 50.8 GB (23,405), link previews 2.3 GB (13,530), other 0.5 GB, audio 0.2 GB, stickers 36 MB. Not on this Mac: 10.5 GB (1,023 items). No chat: 474 items, 1.5 GB.
- 728 of 2,081 chats have attachments. Top conversation 21.8 GB; one group chat has 6 items, 3.8 GB, none on this Mac.

**S2 — chat.db (2026-12-03)**
- All expected columns exist on macOS 27.2 (attachment has 27 columns, message 103). Snapshot copy of chat.db (705 MB) + WAL + SHM is near-instant; a read-only open of the copy sees un-checkpointed WAL rows (unit-tested).
- 367k messages, 2,081 chats, 1,658 handles, 40,971 attachments. `SUM(total_bytes)` = **148.0 GB**; only 120 rows have 0, none NULL.
- **Not-downloaded attachments keep `total_bytes`:** 864 rows with `transfer_state` 0 and no `filename` total 10.2 GB. `transfer_state` 5 = downloaded (39,870 on disk, 136.8 GB).
- On disk: `~/Library/Messages/Attachments` holds 50,913 files, 166.0 GB allocated. 8,520 `.mov` files (43.4 GB) have no attachment row; 6,919 of them (33.9 GB) sit next to a referenced file. ~~These are Live Photo videos that `total_bytes` misses~~ — **corrected the same day:** `total_bytes` already includes Live Photo videos (11.7 GB); the rest are local copies (see MessagesScanner below).
- Totals vs Apple's 217 GB: `total_bytes` 148 GB is the best measure. **~69 GB (32%) is unexplained** — open question: older history only in iCloud (attachments here start in 2019)? Messages text, or something else Apple counts? Stale Apple figure?
- Per year: 5–27 GB/year since 2019; 2023–2026 are 23–27 GB each. Video is 94 GB of the 148 GB. Top conversation 21.8 GB; top 10 ≈ 75 GB.
- 266 attachment rows have no message; 467 aren't reachable through chat joins. The main query loses ~1% of rows; fine for M1.

**S3 — Full Disk Access (2026-12-03)**
- `FullDiskAccess.check()` (open chat.db `O_RDONLY`; EPERM/EACCES → denied) reports correctly. There is no system prompt for FDA: the user adds the app in System Settings; the app can only open the pane (`x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles`).
- With the self-signed "Reclaim Dev" identity, FDA **persisted across two rebuilds**.

**S3b — Folder picker instead of FDA (2026-12-07, macOS 27.2)**
Probe: unsandboxed, ad-hoc-signed app with its own bundle id and no FDA, launched via `open`.
- Choosing `~/Library/Messages` in `NSOpenPanel` → `chat.db` is readable. `Messages/Attachments` is still **EPERM**: the grant for the parent folder doesn't cover it, because Attachments is protected on its own.
- Choosing `~/Library/Messages/Attachments` itself (panel opened with `directoryURL` = Attachments) → the full tree is readable (107,344 entries, 148 GB, file contents readable).
- Both grants **persist**: after a relaunch the plain paths open even before the security-scoped bookmark is resolved, and that still held after re-signing. Keep the bookmark anyway (`.withSecurityScope`, resolves `stale=false`).
- So FDA isn't required: two picker steps (Messages folder, then Attachments) give everything the scanner, matcher and exporter read. Spotlight (`mdfind`) returns nothing from these folders without access, so it's no shortcut.

**S4 — Contacts (2026-12-03)**
- `CNContactStore` loads 126 contacts in ~0.1 s. Digit matching with a last-9-digits fallback resolves only 192 of 1,658 handles, but those handles carry **79.0 of 80.0 GB** of incoming attachment bytes — most unresolved handles are one-off senders. Good enough; no phone-number library needed.
- Attachments sent by the user have no sender handle (`is_from_me`), so per-person bytes must come from the chat's participants, not `message.handle_id`.

## Clutter (M5, 2026-12-05)
- `ClutterAnalyzer` runs on every eligible photo (not screenshots): 512 px render, `CalculateImageAestheticsScoresRequest` (score + `isUtility`), Laplacian variance of the sharpest of 4×4 tiles (so a sharp subject on a blurred background isn't "blurry"), mean brightness. 16,443 photos in 39 s cold (8 at a time), cached in `similarity.sqlite` → `clutter`, keyed like the other caches.
- Real-library spread: sharpness p1 217, p5 556, median 2,774; aesthetics p10 0.29, median 0.49 (most photos score positive); brightness median 0.47.
- **Blur rule (contact sheets, `--spike --clutter-survey`):** sharpness < 100 and aesthetics < −0.3 catches walls, floors, pocket shots, motion-blurred frames; it also catches some blurry keepsakes (a baby close-up, a blurred couple shot), which is fine because each item is decided by hand. Sharpness alone is not enough (sky, sea and gradients are soft but fine); aesthetics alone is too aggressive (dark party photos score −0.8 while sharp). Near-black frames: brightness < 0.015 and aesthetics < 0 (night shots at 0.02–0.03 are real photos).
- `isUtility` finds receipts, labels, serial numbers, photos of screens: 1,569 here (7.1 GB). Looked right on a 24-item sample.
- Test copies made with `PHAssetCreationRequest` from a screenshot's original keep the screenshot subtype.
- Deleting a test copy through `TriageRemover` finished in ~2 s with no Photos dialog seen during the first check on 2026-12-05, but the author's own test later showed Photos' confirmation as usual, so Photos does not skip it for items the app created.

## Video players (2026-12-05)
- One video on its own plays in AVKit's `AVPlayerView` (`SystemPlayerView`, inline controls: play/pause, ±15 s, scrubber, PiP, full screen; HDR handled by AVKit): Clutter, the Similar Photos preview, Make Videos Smaller → Play, Messages → In Photos compare. Space is `AVPlayer.togglePlayback()` everywhere (pause, resume, replay from the start after the end).
- The Make Videos Smaller **Compare** sheet keeps the bare HDR `PlayerView` layer with its own bar: `ComparePlayers` starts both videos on one host-clock tick and seeks them together; per-pane system controls would let the two drift. Its 2×/4× zoom sizes the layer view, which would push AVKit's controls off screen.
- The single-video Play sheet lost its 2×/4× zoom and frame-step buttons when it moved to AVKit's player (the zoom resized the view, which would push the controls off screen; AVKit steps frames with the arrow keys when the player has focus; checked by the author 2026-12-05).

## Liquid Glass (2026-12-07)
- macOS decides the look from the SDK version written in the binary (`LC_BUILD_VERSION` → `sdk`), not from the SDK used to compile. SwiftPM's link writes the deployment target there (`sdk 15.0`) even when building against the macOS 27 SDK, so the app ran in compatibility mode (pre-26 look). `build.sh` rewrites it with `xcrun vtool -set-build-version macos 15.0 <SDK> -replace` before signing; check with `otool -l …/Reclaim | grep -A4 LC_BUILD_VERSION`.
- With the real SDK version, standard chrome becomes Liquid Glass by itself: the sidebar, toolbar buttons (round glass), capsule buttons, segmented pickers, sheets.
- `Design/Glass.swift` holds the glass we add, each with the pre-26 look as fallback (the app still runs on macOS 15): `floatingControl(size:)` for round buttons over photos/video, `bottomActionBar` for a job's action bar over its scroll view (`safeAreaBar` + `.scrollEdgeEffectStyle(.hard, for: .bottom)`; the default effect left the page fully visible under the bar's text).
- Glass is for controls that float over content. Cards (`GroupedRows`), storage bars, status tags and the Keep/Remove marks on photos stay solid. On macOS 26 cards drop the hairline border for `quaternarySystemFill` with continuous corners (`cardBackground()`), like System Settings' sections; `quinarySystemFill` nearly vanished in light mode.
- Screen titles live in the toolbar (`.navigationTitle`, set per screen; `JobScreen` sets it from `title`); the page keeps only the hero number. The Clutter deck puts its back button in the toolbar (`.navigation`) and "N of M left" in `.navigationSubtitle`.
- `sidePanel` is the system `.inspector` on macOS 26 and the custom slide-in panel before (on older systems the inspector's click targets sat ~52 pt off from its drawn content). Checked 2026-12-07 with real mouse clicks (Messages inspector, scrolled and not): clicks land where things are drawn. The page needs `.frame(minWidth: 0, maxWidth: .infinity)` before `.inspector`, or the inspector ran past the window's right edge.
- The sidebar is the system `List(selection:)` with `.listStyle(.sidebar)`; it handles arrow keys itself.
- Every control on the pages is glass on macOS 26 (2026-12-07, third pass): `primaryAction`/`destructiveAction` = `.glassProminent`, `secondaryAction`/`inlineAction` = `.glass`; segmented choices use `GlassSegmentedPicker`: a recessed track with ONE glass thumb behind the labels, placed with `matchedGeometryEffect` on the chosen option, so it slides. Per-option glass morphed with `glassEffectID` popped in and zoomed instead of sliding. VoiceOver reads the options as buttons with the selected trait; an `accessibilityRepresentation` with the system picker reported frames that didn't match the drawn options. The system `.segmented` picker on this OS draws a flat accent-filled segment, not glass. `glassCapsule(tint:)` is for badges over photos (Keep/Remove, durations), album chips and Home's Start pills; it sets the text colour itself (white on tinted glass, label colour on clear glass; white on clear glass was unreadable in light mode).
- Inside a `GlassEffectContainer`, glass in a `.background` drew over the label and blurred it; the picker therefore uses no container, and its thumb sits in the HStack's `.background`.
- Settings panes are grouped `Form`s (System Settings look). Screen switches are instant: the old 0.18 s crossfade showed two pages (and their toolbars) overlapping.
- Not glass on purpose: status tags, cards, storage bars, charts, link buttons.
- A picker that swaps a lot of content (Similar Photos To Review / Done, ~1,800 groups) uses `deferCommit`: the thumb slides on the picker's own state, and the real selection changes 0.25 s later inside a no-animation transaction. Changing it in the same animated transaction stalled the slide (the whole list re-sorted and rebuilt on the first frame) and animated old cards into new ones, which looked wrong. `SimilarModel.list` now computes each group's sort key once instead of in every comparison.
