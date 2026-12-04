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

Persistent data lives in `~/Library/Application Support/Reclaim/` (`index.sqlite`, `journal.sqlite`). Temp media goes in `~/Library/Caches/Reclaim/work/` and is deleted per batch. Nothing goes in the repo or iCloud Drive.

## Photos (PhotoKit on macOS)
- Access: `PHPhotoLibrary.requestAuthorization(for: .readWrite)`. PhotoKit only sees the **System Photo Library**.
- Enumerate: `PHAsset.fetchAssets(with: options)` with `includeAllBurstAssets = true`, `includeHiddenAssets = true`. To include Shared Library items, set `includeAssetSourceTypes` explicitly **(verify the right option on macOS 27)**.
- Per-asset resources: `PHAssetResource.assetResources(for:)` → `.type` (`.photo`, `.video`, `.pairedVideo` (Live Photo), `.fullSizePhoto`/`.fullSizeVideo` (edited renders), `.alternatePhoto` (RAW+JPEG), `.adjustmentData`, …), `uniformTypeIdentifier`, `originalFilename`.
- Size: `resource.value(forKey: "fileSize") as? Int64` — undocumented KVC key, widely used. Wrap it in one function so it can be replaced. **(verify for iCloud-only originals)**
- Useful properties: `mediaType`, `mediaSubtypes` (`.photoLive`, `.photoScreenshot`, `.photoHDR`, `.videoHighFrameRate` (slo-mo), `.videoTimelapse`, `.videoCinematic`, `.spatialMedia` **(verify name)**), `burstIdentifier`, `representsBurst`, `burstSelectionTypes` (`.autoPick`, `.userPick`), `isFavorite`, `isHidden`, `hasAdjustments`, `creationDate`, `location`, `pixelWidth/Height`, `duration`, `sourceType`.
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
| Favorite, hidden | ✅ | request properties |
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

## Video re-encoding (M3)
- Pipeline: `AVAssetReader` (decompressed video, passthrough audio where possible) → `AVAssetWriter` HEVC via VideoToolbox (hardware). Set `AVVideoAverageBitRateKey`, keep frame rate, keep color properties (`AVVideoColorPropertiesKey`), 10-bit for HDR (`kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange`). Copy `asset.metadata` (incl. `com.apple.quicktime.location.ISO6709`, `creationdate`, make/model). `AVAssetExportSession` with HEVC presets is a simpler fallback but gives no bitrate control.
- Starting bitrate targets (HEVC, "Balanced") — **unverified starting points; tune on real samples, compare visually:**

| Source | Target |
|---|---|
| 4K 60 fps | 18 Mbps |
| 4K 24–30 fps | 12 Mbps |
| 1080p 60 fps | 8 Mbps |
| 1080p 24–30 fps | 5 Mbps |
| 720p | 3 Mbps |

  Typical iPhone originals are much higher (4K60 HEVC ≈ 40–50 Mbps, ~350–400 MB/min). "Visually lossless" ≈ ×1.6, "Small" ≈ ×0.6. Optional downscale 4K → 1080p for old videos.
- Skip in v1: slo-mo, Cinematic, spatial, ProRes/Log, edited, < 20 MB, Shared Library items not owned.

## Messages (chat.db)
- Location: `~/Library/Messages/chat.db` (+ `chat.db-wal`, `chat.db-shm`); attachments under `~/Library/Messages/Attachments/xx/yy/<GUID>/<filename>`. Reading requires **Full Disk Access** for Reclaim.app (no sandbox).
- **Read procedure:** copy the three files to a temp dir, open the copy with `sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY, nil)`. Never open the live DB for writing; never modify anything under `~/Library/Messages`.
- Schema (reference: ReagentX/imessage-exporter source) **(verify columns on macOS 27 in S2)**:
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
- `filename` starts with `~` — expand with the user's home. `isOnDisk` = file exists at that path.
- Deletion: only via Messages UI (conversation → Info → Photos/Files) or System Settings → General → Storage → Messages. With Messages in iCloud on, those deletions sync to all devices and can't be undone. Deleting files in Finder frees only local disk and can leave broken placeholders.
- Opening a conversation: no documented URL for an existing conversation. `imessage://<handle>` / `sms:<handle>` may open a compose window to that person — test on macOS 27; otherwise show copyable instructions.
- Names: `CNContactStore` lookup by normalized phone/email (Contacts permission optional).

## Similarity & scoring (M2, M4)
- Feature prints: Vision `GenerateImageFeaturePrintRequest` (new Swift API, macOS 15) or `VNGenerateImageFeaturePrintRequest`; distance via `computeDistance`. Store prints (with Vision revision) in `index.sqlite`; compute on downsized images (request ~512 px thumbnails via `PHImageManager` with `deliveryMode = .highQualityFormat`, network allowed).
- Aesthetics: `CalculateImageAestheticsScoresRequest` → `overallScore` (−1…1), `isUtility` (screenshots/documents). Developers report odd results in the simulator; this is a Mac app so N/A, but sanity-check scores.
- Faces: `VNDetectFaceCaptureQualityRequest` (quality 0…1), `VNDetectFaceLandmarksRequest` (eye openness via eye-contour aspect ratio).
- Sharpness: variance of Laplacian (vImage/Accelerate or Core Image) on face crops / saliency region.
- Messages ↔ Photos matching: pre-filter candidates by date window and aspect ratio before comparing prints; byte hashes rarely match because Messages re-encodes.

## Index store (sketch)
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

## Verified on this Mac
_(macOS 27.2.1, Xcode 27.0, Swift 6.4 — add findings with dates)_
- 2026-12-03: scaffold builds with SwiftPM; Swift Testing works via `swift test`.
