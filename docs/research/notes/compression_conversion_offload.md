# Compression, Format Conversion, Live Photo Stripping and Offload Tools for Apple Photos (as of Dec 2026)

Research date: 2026-12-03. Sources: App Store listings, developer knowledge bases, osxphotos docs, Apple Support and developer docs, Apple Community threads. App Store pages show release dates without years for recent versions, so "latest version" dates below are best read as 2025–2026 and are marked where unclear. 17 tool calls were used, so several named products could not be checked (see Gaps throughout).

**Headline finding for the planned product:** Apple's Shared Albums storage exemption **changed with OS version 27**. Shared albums created in iOS, iPadOS, macOS or visionOS 27 or later **do count** toward the owner's iCloud storage and are stored at full resolution in original formats. Only albums created in version 26 or earlier keep the old "doesn't count, 2048 px / 720p" behavior. ([Apple Support 148868, published Nov 19, 2026](https://support.apple.com/en-us/148868))

---

## 1. Product landscape: platform, pricing, paywalls

### Takeaway
The iOS market is crowded with cheap freemium video compressors (one-time IAPs of $2.99–$39.99 plus ads, few subscriptions) and a newer wave of format and Live Photo converters (2025–2026). On Mac there is no mainstream consumer app that compresses or converts media inside the Photos library. Mac tools are mostly about exporting, moving between libraries, and editing metadata (osxphotos, PowerPhotos). Some newer converters (Raw To HEIC, PixShrink) are multiplatform iOS/Mac apps.

### Cited Findings

**iOS video compressors**
- **Video Compress – Shrink Vids** (Brachmann Online Marketing GmbH & Co. KG). Free with ads. IAPs: Premium $6.99, Unlimited $22.99, Remove Ads $6.99, plus "voluntary payment" tiers of $3.99–$5.99. No subscription. Rated 4.7 from 3.7K ratings. Version 3.1.1 ("Oct 23", year not shown). Requires iOS 18+. Privacy labels list tracking data including location. — [App Store](https://apps.apple.com/app/id997699744)
- **Compress: Video Compressor** (Le Giang Nam / RockyBrain). Free with IAPs: $2.99, $19.99, Lifetime $39.99. No subscription. Rated 4.7 from 583 ratings. Version 2.1.7 (June 18; the prior version is dated 07/08/2025). — [App Store](https://apps.apple.com/us/app/id1628271142)
- **Video Compressor Pro – Resize** (ENDEVLAB). Free with IAPs: Premium $7.99 / $0.99, Lifetime $14.99. Has ads and third-party tracking. Launched 11/19/2025, now at v1.6.1. Only 2 ratings. — [App Store](https://apps.apple.com/us/app/id6755173125)
- Other compressors found but not examined: Video Compressor & Editor (id1131139179), TinyVideo (id6749255592), Kompresso (id6740043017), Video Compress – Clean Storage (id1672917469), Compressa photo compressor (id6837585355). — [search results / App Store](https://apps.apple.com/app/id1131139179), [TinyVideo](https://apps.apple.com/dk/app/tinyvideo-video-compressor/id6749255592), [Kompresso](https://apps.apple.com/th/app/id6740043017), [Compressa](https://apps.apple.com/app/id6837585355)

**Cleaner suites with compression (iOS)**
- **CleanMy®Phone** (MacPaw) has a video compression module and a Live-to-still module. — [MacPaw KB: compress videos](https://macpaw.com/support/cleanmyphone/knowledgebase/compress-videos), [MacPaw KB: live to still](https://macpaw.com/support/cleanmyphone/knowledgebase/live-to-still)
- **Clever Cleaner** (CleverFiles) added video compression and a swipe mode in a release covered by MacObserver (article blocked with HTTP 403, so details are unverified). It also has a Live Photo conversion option that shows the real size of each Live Photo, including the video portion. — [MacObserver (403)](https://www.macobserver.com/?p=416890), [CleverFiles how-to](https://www.cleverfiles.com/howto/convert-live-photos-to-still-iphone.html)

**Format converters (photos → HEIC/HEIF, video → HEVC)**
- **Raw To HEIC: Photo Converter** (Sandro Gumz). Runs on iPhone, iPad, Mac (macOS 15+) and Vision Pro. Free tier allows 50 conversions per day. Full version costs $9.99/yr or $19.99 lifetime; Family Pass costs $5.99/mo, $39.99/yr or $149.99 lifetime. v2.21 is current (2.20 Nov 11, 2.17 Nov 3; free tier added in 2.1, Jul 11). 5.0 from 4 ratings. — [App Store](https://apps.apple.com/app/id6763160757)
- **PixShrink – HEIF Conv.** (formerly "HEIF & HEVC Converter", by Blanboom). Runs on iPhone/iPad (iOS 26+), Mac (macOS 26+, Apple silicon) and visionOS. Costs $0.99/mo, $2.99/yr or $4.99 lifetime. **Saving converted media back to the system library requires a purchase.** v3.3 (Oct 8) mentions iOS 27 compatibility; v1.0 was 04/14/2025. Too few ratings to display. — [App Store](https://apps.apple.com/app/id6744530166)
- **HEIC Convert** (Genius App) converts JPEG → HEIC. Its listing warns you cannot get back to the original image and advises a backup. Reviews are mixed. — [App Store](https://apps.apple.com/us/app/id1293843099) (via search summary only; not fetched)
- PicSquash (id6768779530) appeared in search but was not examined. — [App Store](https://apps.apple.com/app/id6768779530)

**Live Photo → still tools (iOS)**
- LiveConvert (free + IAP), DeLive: Live Photo Cleaner, LitePhoto: Live Photo Off, Live Cutter, Export LivePhoto. — [LiveConvert](https://apps.apple.com/us/app/liveconvert-save-storage/id6747953805), [DeLive](https://apps.apple.com/us/app/-/id6757827547), [LitePhoto](https://apps.apple.com/app/id6756977645), [Live Cutter](https://apps.apple.com/us/app/live-cutter/id1456293580), [Export LivePhoto](https://apps.apple.com/us/app/id6738834679)

**Mac tools**
- **osxphotos** is a free, open-source Python CLI by Rhet Turnbull, currently version 0.78.2 per the docs page. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html), [GitHub](https://github.com/RhetTbull/osxphotos)
- **PowerPhotos** (Fat Cat Software) is commonly recommended in Apple Community for moving photos from the iCloud-synced System Photo Library to an archive library on an external drive. Per a user report, the free trial is not enough to move items out of iCloud-synced libraries. — [Apple Community DOC-250007556](https://discussions.apple.com/docs/DOC-250007556), [Apple Community DOC-250002161](https://discussions.apple.com/docs/DOC-250002161), [thread 255008832](https://discussions.apple.com/thread/255008832)

### Inferences
- Pricing norms: one-time IAPs between $5 and $40 dominate the iOS compressor space. Subscriptions appear mainly in converters, and even those are very cheap (PixShrink at $2.99/yr). A Mac-first paid utility competes against cheap iOS tools and free osxphotos, so it will need to win on safety and metadata fidelity rather than price.
- No Mac-native consumer GUI was found that converts or compresses media *inside* Photos with metadata preservation. Raw To HEIC and PixShrink (both iOS-first Catalyst/multiplatform apps) come closest. This looks like the white space the planned app would fill.

### Gaps
- Not verified: "Compress Videos & Resize Video" (the Fabian Brokl attribution could not be confirmed), Cleaner Kit, "Lossless", "Shrink", "Photo Compress", and "Lively". Clever Cleaner's pricing and compression specifics were also not verified (the MacObserver page returned 403).
- Not researched within budget: Photos Workbench, Permute, HandBrake, Apple Compressor, iMazing photo export, Google Takeout-style tools, and "Parallel"-type offload apps. Pricing and behavior for these are not in these notes.

---

## 2. Replace original vs. save a copy, and metadata preservation

### Takeaway
Every iOS app examined "replaces" an original the same way: it creates a new asset, then deletes the original through PhotoKit, which sends it to Recently Deleted and shows a system confirmation. Metadata fidelity varies widely. Date and GPS are the most commonly advertised. Favorites and album membership are claimed only by the newer converters (Raw To HEIC, PixShrink). None of the examined apps mentions people/faces, and only Raw To HEIC claims captions/keywords.

### Cited Findings
- **CleanMy Phone:** after compression a results screen offers "Continue", which replaces the originals. The originals "will be moved to the Recently Deleted album in the Photos app" and "The compressed videos are saved to your photo library." "Cancel Compression" discards the outputs. The knowledge base says nothing about date, location, favorites or albums. — [MacPaw KB](https://macpaw.com/support/cleanmyphone/knowledgebase/compress-videos)
- **CleanMy Phone Live → still:** converts up to 100 photos at once, and the original goes to Recently Deleted, which must be emptied to free space. — [MacPaw KB live-to-still (via search summary)](https://macpaw.com/support/cleanmyphone/knowledgebase/live-to-still)
- **Video Compress – Shrink Vids:** saves the compressed video to Photos. Deleting the original is optional, and the deleted original may stay in Recently Deleted until removed separately. The listing claims date/time and GPS are kept. Favorites and albums are not mentioned. — [App Store](https://apps.apple.com/app/id997699744)
- **Video Compressor Pro – Resize:** has a replace-original option and claims the recording date, time and location are kept so the video stays in place in the gallery. Favorites and albums are not mentioned. — [App Store](https://apps.apple.com/us/app/id6755173125)
- **Compress: Video Compressor:** the listing makes no replace or metadata claims. A user review (06/25/2023) says it "does not keep the time, date and GPS location of the original video", so the compressed video is stamped with the current date. This may have been fixed later. — [App Store](https://apps.apple.com/us/app/id1628271142)
- **Video Compressor & Editor (id1131139179):** a reviewer says it keeps the "created" date and GPS, and that every other app they tried stripped them. — [App Store (search summary)](https://apps.apple.com/app/id1131139179)
- **TinyVideo:** offers a choice between save and replace, with an optional setting to keep creation date and location. — [App Store (search summary)](https://apps.apple.com/dk/app/tinyvideo-video-compressor/id6749255592)
- **Kompresso:** added a toggle to preserve the original metadata of videos. — [App Store (search summary)](https://apps.apple.com/th/app/id6740043017)
- **Compressa:** lets the user review before deleting. Deletion triggers the iOS confirmation, and items stay in Recently Deleted for 30 days. — [App Store (search summary)](https://apps.apple.com/app/id6837585355)
- **Clever Cleaner:** after compression the user chooses to delete or keep the original. A third-party guide (Handy Recovery, a CleverFiles-affiliated site) warns that metadata such as creation date "may not always transfer cleanly." — [Handy Recovery](https://www.handyrecovery.com/compress-video-on-iphone/), [CleverFiles how-to](https://www.cleverfiles.com/howto/compress-a-video-on-iphone.html)
- **Raw To HEIC:** deleting originals is opt-in per batch. A RAW "is never removed until its HEIC is saved and verified." Originals can first be archived to a folder or external drive (v2.7+). It claims to carry over albums, favorites, capture date, location, EXIF (camera/lens/exposure), captions and keywords. Marketing says edits stay, but the metadata list doesn't include them. — [App Store](https://apps.apple.com/app/id6763160757)
- **PixShrink:** "Original media will be deleted after conversion", and the listing advises a backup. Converted media stays in its original albums. Location and favorites are preserved "as much as possible". Live Photo pairing is maintained. Date preservation is not mentioned. — [App Store](https://apps.apple.com/app/id6744530166)
- **HEIC Convert:** the listing warns you cannot get back to the original image. — [App Store (search summary)](https://apps.apple.com/us/app/id1293843099)
- **LiveConvert:** claims the date and quality are unchanged and that images keep their order in Photos. — [App Store (search summary)](https://apps.apple.com/us/app/liveconvert-save-storage/id6747953805)
- **Built-in iOS:** turning off "Live" on a photo only changes how it displays, and the video data remains. "Duplicate as still" keeps both versions, so the user must delete the original manually. — [MacPaw how-to](https://macpaw.com/how-to/convert-live-photo-to-still-image-iphone), [CleverFiles how-to](https://www.cleverfiles.com/howto/remove-live-photos-on-iphone.html)

**osxphotos (Mac)**
- `import` can set title, description, keywords, location and albums (including folder hierarchies via `--split-folder`), and favorites from XMP:Rating (requires exiftool). It can parse dates from filenames or folders and set timezones. It reads XMP, JSON or **Google Takeout JSON** sidecars. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- `import` handles duplicates with `--dup-check` (Photos' own prompt), `--skip-dups` (fingerprint match), and `--dup-albums`, which adds the existing copy to the albums the skipped file would have joined. `--resume` tracks progress in a database. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- On macOS 11+, `import` brings in photo+video pairs, bursts, edited files and RAW+JPEG together. `--auto-live` turns same-name photo+video pairs into Live Photos (it modifies the files first). Adjustments survive only with a matching .AAE file and naming; otherwise edited files import as separate assets. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- Import uses AppleScript one photo at a time, and each photo gets its own import group. The docs state that **Photos does not reliably set metadata through AppleScript** and recommend `--exiftool`. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- No osxphotos command was found that deletes or replaces library items in place. `export --cleanup` and `--overwrite` only touch the export folder. `batch-edit` changes title, description, keywords, location, favorite and album on the *currently open* library, and its `--undo` cannot undo album additions. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- One GitHub discussion reports that import can create a second album with the same name as an existing one, because it takes album names from folders. — [osxphotos discussion #907 (search summary)](https://github.com/RhetTbull/osxphotos/discussions/907)
- `push-exif` writes Photos database metadata (keywords, persons, location, date, title, description) into the *original files* with exiftool. The docs warn it modifies originals and advise against using it on iCloud-managed libraries. Classic shared album photos are skipped. — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)

**PowerPhotos**
- Moving between libraries preserves albums, metadata and adjustments per Apple Community guides. An older (Catalina-era) thread says named faces could not be carried over this way, and this is unverified for current versions. — [Apple Community DOC-250002161](https://discussions.apple.com/docs/DOC-250002161), [Apple Community search summary](https://discussions.apple.com/thread/255008832)

### Inferences
- The industry-standard "replace" is create-new + `deleteAssets`. Advertised fidelity stops at date and GPS for most video compressors. People/faces, captions, keywords, edit history (adjustment data) and shared-album membership are essentially unaddressed, which is a differentiation opportunity: a "metadata fidelity report" per asset before deleting.
- Raw To HEIC's "verify then delete" pattern and its archive-originals option are the closest prior art to a "non-destructive" positioning.
- On Mac, osxphotos import plus exiftool sidecars is the de facto power-user path for re-importing re-encoded files with metadata. Its documented AppleScript unreliability is a warning sign for any approach that is not PhotoKit-based.

### Gaps
- No source confirms that any app preserves People/faces, Memories inclusion, hidden status, or shared-library (iCloud Shared Photo Library) attribution on replaced assets.
- Whether favorites and albums are carried over by the video compressors (Shrink Vids, Video Compressor Pro, Clever Cleaner, CleanMy Phone) is not stated in their listings.

---

## 3. Codec and quality controls, savings estimates, batch and background processing

### Takeaway
Controls range from simple resolution presets with a bitrate slider (Shrink Vids) to full bitrate/FPS/dimension control (Compress). Pre-run size estimates exist in some apps (Shrink Vids, Raw To HEIC). Batch support is common but often capped (CleanMy Phone allows 5 videos at a time and needs the app in the foreground). Background processing is advertised only by the newer converters (PixShrink on iOS 26 background tasks; Raw To HEIC with Live Activity / Mac menu bar).

### Cited Findings
- **Shrink Vids:** presets for 1080p, 720p, 540p, 480p and 360p, plus a bitrate slider. Shows estimated new size before and after compression, plus device storage, and offers a before/after preview. Output codec is not named; tested sources include HEVC, H.264, drone and GoPro footage. A user reports 4K input can only go down to 1080p, not to a compressed 4K. Another user saw output at about 1/3 of the original size at default 1080p settings. Batch is supported, but the developer advises against selecting too many. — [App Store](https://apps.apple.com/app/id997699744)
- **Compress: Video Compressor:** controls for bitrate, FPS and dimensions, MP4 or MOV output, and batch since v2.0. Codec and savings estimate not stated. — [App Store](https://apps.apple.com/us/app/id1628271142)
- **Video Compressor Pro:** batch support ("Compress multiple videos at once"). No codec or bitrate detail given. — [App Store](https://apps.apple.com/us/app/id6755173125)
- **CleanMy Phone:** "Select up to 5 videos to compress at a time". You must "keep the app open until it completes". No presets or savings estimate documented. Claims compression "without noticeable quality loss". — [MacPaw KB](https://macpaw.com/support/cleanmyphone/knowledgebase/compress-videos)
- **Raw To HEIC:** shows expected space savings before conversion and claims "up to 10× smaller". Has an HDR slider (Subtle to Max) and keeps HDR via ISO 21496-1 gain maps. No explicit quality slider is listed. Runs batches in the background with Live Activity on iPhone or a menu bar item on Mac. "Turbo Mode" runs parallel conversion on Mac/iPad. — [App Store](https://apps.apple.com/app/id6763160757)
- **PixShrink:** photos convert to HEIF, videos to HEVC, and the Live Photo video follows the video quality setting. HDR and gain maps are kept. Media types (e.g., videos, PNG) can be excluded. Says converted videos "will no longer be larger than the originals". Supports whole-library or selected-item conversion, background scanning and conversion on iOS 26, and pause/resume/cancel that survives a relaunch. RAW conversion exists but is off by default. — [App Store](https://apps.apple.com/app/id6744530166)
- No examined listing mentions slo-mo (high-frame-rate with a variable-speed edit) handling, ProRes-specific handling, Cinematic-mode depth data, or spatial video. — [Shrink Vids](https://apps.apple.com/app/id997699744), [PixShrink](https://apps.apple.com/app/id6744530166)

### Inferences
- A "refuse to make it bigger" guard (PixShrink) and a pre-run savings estimate (Shrink Vids, Raw To HEIC) are now table stakes.
- Using iOS 26 background tasks or a Mac menu bar agent for long jobs is the emerging norm. A Mac-first app has an advantage here: no foreground requirement, more disk, and faster encoding.
- Special video types (slo-mo, Cinematic, spatial, ProRes, Log) appear unhandled by competitors. Explicit handling, or excluding them by default, is a safety differentiator.

### Gaps
- Actual default output bitrates and codecs for most compressors are undocumented.
- HandBrake, Permute and Compressor workflows (export → encode → re-import) were not researched.

---

## 4. Handling of iCloud-only originals and batch limits

### Takeaway
Few apps document iCloud handling. PixShrink is the clearest: it shows download progress and has a cellular toggle. On Mac, archive and move workflows (PowerPhotos, osxphotos) require originals to be local first, which means turning off "Optimize Mac Storage" and having enough disk space.

### Cited Findings
- **PixShrink:** shows download progress for originals fetched from iCloud and lets users disable iCloud downloads over cellular. — [App Store](https://apps.apple.com/app/id6744530166)
- **osxphotos export:** `--download-missing` asks Photos to fetch missing originals from iCloud via AppleScript. It is slow, needs internet, works only for iCloud-synced libraries, and exports only the primary photo of a burst. `--use-photokit` is a "highly experimental alpha feature". — [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- **PowerPhotos:** cannot move photos out of an iCloud Photos library if the originals haven't been downloaded. Users advise turning off Optimize Storage first, which needs enough free disk space for all originals, and checking for "Incomplete items" warnings afterward. The external drive must be prepared for Photos and wired. Only one library per Mac can sync with iCloud, so the archive library no longer syncs. — [Apple Community DOC-250007556](https://discussions.apple.com/docs/DOC-250007556), [thread 252816634](https://discussions.apple.com/thread/252816634), [thread 255008832](https://discussions.apple.com/thread/255008832)
- **Batch limits:** CleanMy Phone allows 5 videos per compression batch and up to 100 photos per Live-to-still batch. Shrink Vids advises against large selections. Raw To HEIC's free tier allows 50 conversions per day. — [MacPaw KB](https://macpaw.com/support/cleanmyphone/knowledgebase/compress-videos), [MacPaw live-to-still (search summary)](https://macpaw.com/support/cleanmyphone/knowledgebase/live-to-still), [Shrink Vids](https://apps.apple.com/app/id997699744), [Raw To HEIC](https://apps.apple.com/app/id6763160757)

### Inferences
- An app that streams originals from iCloud one batch at a time, processes them, verifies and replaces them, then evicts local copies would avoid the "need disk space for the whole library" problem that blocks PowerPhotos and osxphotos users. This is a plausible Mac-first advantage.

### Gaps
- None of the iOS video compressors (Shrink Vids, Compress, Video Compressor Pro, CleanMy Phone, Clever Cleaner) documents iCloud-only asset handling.

---

## 5. Common complaints

### Takeaway
The recurring pain points are lost capture dates and GPS on compressed videos, originals lingering in Recently Deleted (so no space is actually freed), paywalls and ads, and quality or audio artifacts. Duplicate albums on import are a Mac-side complaint about osxphotos.

### Cited Findings
- Lost date and GPS: "does not keep the time, date and GPS location of the original video" (Compress, 2023 review). Another reviewer says every app except Video Compressor & Editor stripped date and location. — [Compress App Store](https://apps.apple.com/us/app/id1628271142), [Video Compressor & Editor (search summary)](https://apps.apple.com/app/id1131139179)
- Audio artifacts: a reviewer noticed background noise in the compressed audio that was not in the original. — [Compress App Store](https://apps.apple.com/us/app/id1628271142)
- Paywall and ads: Shrink Vids shows a "buy the paid adfree version" box when offline, even for paid users, and a 2018 review complains of a charge to compress even a small video. — [Shrink Vids App Store](https://apps.apple.com/app/id997699744)
- Resolution ceiling: Shrink Vids cannot output compressed 4K, only 1080p. — [Shrink Vids App Store](https://apps.apple.com/app/id997699744)
- Space not freed: originals go to Recently Deleted and must be emptied (CleanMy Phone, Shrink Vids, Compressa). — [MacPaw KB](https://macpaw.com/support/cleanmyphone/knowledgebase/compress-videos), [Shrink Vids](https://apps.apple.com/app/id997699744), [Compressa (search summary)](https://apps.apple.com/app/id6837585355)
- Metadata on Clever Cleaner may "not always transfer cleanly". — [Handy Recovery](https://www.handyrecovery.com/compress-video-on-iphone/)
- osxphotos import can create duplicate same-name albums, and Photos does not reliably set metadata via AppleScript. — [osxphotos discussion #907](https://github.com/RhetTbull/osxphotos/discussions/907), [osxphotos CLI docs](https://rhettbull.github.io/osxphotos/cli.html)
- PowerPhotos copies made with Optimize Storage on are incomplete, producing "Incomplete items". Faces may not survive (older report). — [Apple Community DOC-250007556](https://discussions.apple.com/docs/DOC-250007556), [thread 255008832](https://discussions.apple.com/thread/255008832)

### Inferences
- A trust-first UX would address the top complaints directly: per-asset metadata diff, a "space actually freed after Recently Deleted" estimate, refusing to emit larger files, and a keep-originals archive. These map one-to-one onto the complaints above.

### Gaps
- No Reddit or MacStories/9to5Mac review content was retrieved within budget. Complaint frequency is therefore anecdotal, drawn from App Store reviews and forums only.

---

## 6. In-place JPEG→HEIC, RAW/ProRAW→HEIF and Live Photo stripping

### Takeaway
These now exist on iOS, and some run on Mac as well. Raw To HEIC (RAW/ProRAW/DNG, plus JPEG/PNG/TIFF re-encode → HEIC, verify-then-delete, claims albums, favorites, date, location, captions and keywords are kept), PixShrink (whole-library HEIF/HEVC conversion including Live Photos, deletes originals), HEIC Convert (JPEG→HEIC, irreversible), and several Live-to-still apps (LiveConvert, DeLive, LitePhoto, CleanMy Phone, Clever Cleaner) all fit. All of them still go through new asset + delete, and the originals sit in Recently Deleted.

### Cited Findings
- Raw To HEIC input: CR3, CR2, CRW, ARW, SR2, NEF, NRW, RAF, ORF, RW2, PEF, 3FR, FFF, DNG and Apple ProRAW. JPEG, PNG, TIFF and HEIC can also be shrunk. Output is HEIC with HDR gain maps. Claims "up to 10× smaller". Has a share-sheet mode for files outside Photos. — [App Store](https://apps.apple.com/app/id6763160757)
- PixShrink converts photos to HEIF and videos to HEVC, supports Live Photos fully (image and video), converts Android Motion Photos to Live Photos, and deletes originals after conversion. — [App Store](https://apps.apple.com/app/id6744530166)
- HEIC Convert: JPEG→HEIC, warning that the original cannot be recovered. Converting JPEG to HEIC is a lossy re-encode. — [App Store (search summary)](https://apps.apple.com/us/app/id1293843099)
- Live Photo strippers: LiveConvert (batch, claims date and order kept), DeLive (bulk removal of the video part), Live Cutter (extract the still, then delete), CleanMy Phone (up to 100 per batch, original to Recently Deleted), Clever Cleaner (shows the Live Photo size including video). — [LiveConvert](https://apps.apple.com/us/app/liveconvert-save-storage/id6747953805), [DeLive](https://apps.apple.com/us/app/-/id6757827547), [Live Cutter](https://apps.apple.com/us/app/live-cutter/id1456293580), [MacPaw KB](https://macpaw.com/support/cleanmyphone/knowledgebase/live-to-still), [CleverFiles](https://www.cleverfiles.com/howto/convert-live-photos-to-still-iphone.html)

### Inferences
- In-place format conversion is no longer novel on iOS. A Mac-first entrant must differentiate on verification, metadata completeness (people, keywords, edits), handling of edited assets, and safe archiving of originals.

### Gaps
- No data was found on the typical size of the Live Photo video component (no source retrieved). The savings each strip operation achieves is therefore unquantified here.
- Whether these converters preserve existing non-destructive edits (adjustment data) is unclear. Raw To HEIC's metadata list omits edits.

---

## 7. Technical facts for building: PhotoKit, savings numbers, Shared Albums

### Takeaway
PhotoKit edits render a new "current version" while the original is kept (revertible). There is no documented API to swap an asset's original resource, which is why every competitor uses create + delete. ProRAW is about 25 MB at 12 MP and about 75 MB at 48 MP. ProRes is up to 30× larger than HEVC. **Shared Albums stopped being a free-storage loophole for albums created on OS 27+.**

### Cited Findings
**PhotoKit**
- Apple's editing guide says the current version contains the rendered output of all past edits. An app can edit further but cannot alter or revert the most recent edit. — [Apple: Editing asset content](https://developer.apple.com/documentation/photokit/editing-asset-content.md)
- `PHAssetChangeRequest` offers revert-to-original. A newer overload chooses which original resource to use as the unadjusted base. A forum thread says the docs state the revert fails if the original isn't on the device, but the poster says this no longer seems to hold (unverified). — [Apple: PHAssetChangeRequest](https://developer.apple.com/documentation/photos/phassetchangerequest.md), [Apple Dev Forums 787423](https://developer.apple.com/forums/thread/787423)
- A community answer says saving content via an editing extension leaves the asset in an "edited" state, with Revert still showing in Photos. That implies the original is retained, so editing does not reduce storage. — [Stack Overflow mirror](https://kiwix.lema.org/stackoverflow.com_en_all_2023-11/questions/52929378/photo-editing-extension-revert-image-to-original)
- Deleted items go to Recently Deleted and must be emptied to reclaim space. Compressa cites a 30-day retention, and the delete requires iOS confirmation. — [Compressa (search summary)](https://apps.apple.com/app/id6837585355), [MacPaw KB](https://macpaw.com/support/cleanmyphone/knowledgebase/compress-videos), [Shrink Vids](https://apps.apple.com/app/id997699744)

**Sizes and savings**
- ProRAW is about 25 MB at 12 MP and about 75 MB at 48 MP (Apple). A 48 MP ProRAW shot measured 63.6 MB on an iPhone 15 Pro in one test. — [Apple Support 119916](https://support.apple.com/119916), [Luminous Landscape](https://luminous-landscape.com/apple-iphone-15-pro-max-raw-file-sizes/)
- 48 MP ProRAW takes up to about 3× the storage of 12 MP shots. — [MacRumors 2022](https://www.macrumors.com/2022/09/09/iphone-14-pro-48mp-photo-size/)
- ProRes files can be up to 30× larger than HEVC. With ProRes off, video defaults to HEVC or H.264. — [Apple Support 109041](https://support.apple.com/109041)
- Apple publishes no bitrate or file-size figures for 4K Dolby Vision, ProRes, ProRes RAW, Apple Log 2 or spatial video on the iPhone 18 Pro. 4K60 is about 2× the per-minute storage of 4K30 (MacObserver's own arithmetic). — [MacObserver](https://www.macobserver.com/tips/round-ups/iphone-18-pro-4k120-prores-storage-math/)
- Shrink Vids reports about 1/3 of the original size at default 1080p (user report). Raw To HEIC claims "up to 10× smaller" for RAW→HEIC (developer claim). — [Shrink Vids](https://apps.apple.com/app/id997699744), [Raw To HEIC](https://apps.apple.com/app/id6763160757)

**Shared Albums (major update, Nov 2026)**
- Albums created in version 27+ (iOS, iPadOS, visionOS, macOS, web): "Photos and videos in shared albums that you own are stored in iCloud in their original formats at full resolution" and "they count towards your iCloud storage". Items participants add also count against the owner. No limit on albums or items beyond the owner's storage. Up to 100 participants. New **temporary shared albums** don't count toward storage and hold up to 5,000 items, with no per-item size limit. — [Apple Support 148868 (published Nov 19, 2026)](https://support.apple.com/en-us/148868)
- Albums created in version 26 or earlier: items "don't count towards your iCloud Storage". Photos are reduced to 2048 px on the long edge (panoramas up to 5400 px wide). Videos can be up to 15 minutes, at up to 720p. Each album holds up to 5,000 items. Limits are 200 shared albums per owner, 200 subscribed albums and 100 subscribers per album. — [Apple Support 148868](https://support.apple.com/en-us/148868)

### Inferences
- A "move low-value media to a legacy shared album" trick (free storage at 2048 px / 720p) only works with albums created before OS 27. Whether existing legacy albums keep the old behavior indefinitely, or can still receive additions, needs verification before any feature relies on it. Temporary shared albums are free but appear to be meant as short-lived.
- Because PhotoKit retains originals under edits, any space saving requires create-new + delete + Recently Deleted purge (the user must empty it, or wait 30 days). The app's savings estimate should state that freed iCloud space arrives only after Recently Deleted is emptied.

### Gaps
- No Apple primary source retrieved confirmed that Recently Deleted items count toward the iCloud quota, though competitor documentation implies it. Also unconfirmed: whether `PHAssetChangeRequest.deleteAssets` can bypass Recently Deleted (believed not). The `PHContentEditingOutput` docs were found but not read in full.
- No authoritative figures were found for iPhone 4K60 HEVC bitrate, 1080p re-encode savings, HEIC-vs-JPEG savings, or Live Photo video size. The commonly cited "HEIC ≈ 50% of JPEG" figure was not sourced in this session.
- Expiry and behavior of temporary shared albums, and whether legacy (≤26) albums remain exempt after the device upgrades, were not detailed on the Apple page.
