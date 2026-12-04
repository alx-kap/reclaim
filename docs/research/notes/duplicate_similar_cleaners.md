# Duplicate / Near-Duplicate / Similar-Photo / Best-Shot Cleaners for Apple Photos (state as of Dec 2026)

Research scope note: about 17 tool calls. Primary sources were App Store listings, vendor help pages, Apple support/developer docs and Apple Community threads. App Store listing data (prices, versions, privacy labels) was read in Dec 2026. Listings show dates without years (e.g. "Nov 26", "Jun 12"), so year attribution is inferred. Several requested products (Remo, Cleaner Kit, Smart Cleaner, Boost Cleaner, Photos Duplicate Cleaner) could NOT be verified within budget; see Gaps.

## 1. Platforms and pricing models (incl. paywall / dark-pattern behavior)

### Takeaway
The iOS cleaner category is dominated by free-download apps with weekly or annual subscriptions and short auto-converting trials. Weekly prices run about $6-12/week (Cleanup), and MacPaw charges $2.99-7.99/month or $19.99-39.99/year. The Mac-side photo-specific tools that are actually established are mostly one-time purchases (PhotoSweeper $14.99) or licenses (PowerPhotos). Clever Cleaner (CleverFiles) markets itself as "100% free," which sets it apart. A Mac-first, one-time or fair-priced product would compete with PhotoSweeper and PowerPhotos on Mac, not with the iOS subscription mills.

### Cited Findings
**Gemini Photos / CleanMy®Phone (MacPaw, iOS)**
- The App Store listing (id1277110040) is now iPhone/iPad only, requires iOS/iPadOS 17.0+, and has no Mac version listed. Its latest version is 2.13.3, dated "Jun 12" with no year shown. — [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- IAPs on the same listing are "CleanMyPhone: Monthly Access $7.99", "CleanMyPhone: Yearly Access $36.99", "Unlimited access $34.99", "Gemini Photos: Monthly Access $2.99 / $4.99" and "Gemini Photos: Yearly Access $19.99 / $39.99". This mix suggests the Gemini Photos listing was rebranded or merged into CleanMy®Phone, with legacy SKUs still listed. — [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- Trial: "1-year subscription with a free trial", with unlimited access for 3 days. It auto-renews unless cancelled 24h before the trial ends. — [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- Review complaints include "Nothing within the app is free" (2021, which said features need $4.99/mo after an auto-renewing trial) and "Great product. Bad subscription." (2022). — [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- The MacPaw FAQ says the app works only on iPhone (iOS 11+ in older FAQ text) and tells users to cancel via Settings > name > Subscriptions. — [MacPaw Gemini Photos FAQ](https://macpaw.com/support/gemini-photos/faq)

**Gemini 2 (MacPaw, Mac)**
- Gemini 2 is still sold and updated. A SourceForge listing shows an update dated 2025-11-20. It is on the Mac App Store and Setapp. — [Mac App Store](https://apps.apple.com/app/id1090488118); [SourceForge](https://sourceforge.net/app/gemini/mac/); [Setapp](https://setapp.com/apps/gemini)
- MacPaw stopped selling and updating CleanMyMac Classic, Gemini Classic and CleanMyMac 3 as of April 2023. Gemini 2 and the new CleanMyMac are the current products. — [Apple Community thread citing MacPaw notice](https://discussions.apple.com/thread/255912122); [MacPaw CleanMyMac Classic page](https://macpaw.com/cleanmymac-classic/review)
- Gemini 2 gained a real-time duplicate-files monitor with alerts in Jan 2021. — [MacRumors](https://www.macrumors.com/2021/01/26/gemini-2-duplicate-files-monitor-mac/)

**PhotoSweeper (Overmacs, Mac)**
- $14.99 one-time on the Mac App Store, with no IAPs listed. Latest version is 5.5.6, dated "Nov 14". — [Mac App Store](https://apps.apple.com/us/app/photosweeper/id463362050)

**PowerPhotos (Fat Cat Software, Mac)**
- Freemium. You need a license to unlock "library merging, deletion of duplicate photos, and unlimited photo copying, metadata editing, and exporting". PowerPhotos 3 added advanced search and bulk metadata editing. A "PowerPhotos 7" sponsorship ran on Six Colors in Jan 2026, which indicates active development. — [SourceForge listing](https://sourceforge.net/app/powerphotos/mac/); [Product Hunt PowerPhotos 3](https://www.producthunt.com/products/powerphotos-3-0/launches); [Six Colors sponsor 2026](https://sixcolors.com/sponsor/2026/01/powerphotos-7/)

**Clever Cleaner (CleverFiles, iOS)**
- Marketed as "100% Free" with "no hidden costs, subscriptions, or premium upgrades" and "generous daily usage". However, at least one regional listing shows "In-App Purchases", so the claims are inconsistent. A newer, separately listed "Clever Cleaner: Phone Cleaner" (id6756286712) also exists, possibly from a different developer. — [App Store GB](https://apps.apple.com/gb/app/id1666645584); [App Store US](https://apps.apple.com/us/app/-/id1666645584); [CleverFiles](https://www.cleverfiles.com/clever-cleaner); [FossBytes review](https://fossbytes.com/clever-cleaner-for-iphone-review-100-free-ad-free-ios-cleaner-app/); [other listing](https://apps.apple.com/app/id6756286712)

**Cleanup: Phone Storage Cleaner (Codeway, iOS)**
- Free with IAPs. "Cleanup Pro 1 Week" is listed at $11.99, $7.99, $7.39, $9.99, $5.95 and other price points, which suggests A/B or regional price testing. "Cleanup Pro 1 Year" is $29.99. The description mentions a "Weekly" and a "Lifetime" subscription, which does not match the IAP list. The trial is 7 days per the description, but one review says 3 days. Ratings are 4.6 from 779K, and it ranks #5 in Utilities. Latest version is 6.28.0, dated "Nov 26". — [App Store](https://apps.apple.com/us/app/id1510944943)
- The description says "No tracking", but the privacy label says "Used to Track You: Purchases, Identifiers, Usage Data". That is a notable inconsistency. — [App Store](https://apps.apple.com/us/app/id1510944943)
- One review describes having to watch ads to delete photos. — [App Store](https://apps.apple.com/us/app/id1510944943)
- Adapty's paywall library shows the phone-cleanup category using weekly plans (e.g. $8.99/week) plus annual plans ($29.99 or $59.99) for a different "Phone Cleanup: Storage Cleaner" app. — [Adapty paywall library](https://adapty.io/paywall-library/phone-cleanup/)

### Inferences
- The iOS category relies on weekly subscriptions with A/B-tested prices and short trials. Undisclosed tracking (the Cleanup label vs. its copy) is a credibility weak spot that a privacy-first, on-device, one-time or fair-priced Mac app can exploit in positioning.
- MacPaw appears to have folded Gemini Photos into the CleanMy®Phone brand on iOS. On Mac, photo de-duplication lives in Gemini 2 (file-level) rather than in a Photos-library-native best-shot tool. This leaves room for a Mac-native "Photos library best-shot" product.

### Gaps
- The exact current price of Gemini 2 (one-time vs. subscription) and of the CleanMyMac subscription were not fetched. MacPaw store pages exist ([macpaw.com/store/gemini](https://macpaw.com/pl/store/gemini)) but were not read.
- Duplicate Photos Fixer Pro (Systweak) pricing was not retrieved.
- Remo Duplicate Photos Remover, Cleaner Kit, Smart Cleaner, Boost Cleaner and "Photos Duplicate Cleaner" were not covered. No source was found or fetched for them in this session, and a "Boost Cleaner" search returned no matching listing.
- The current price of a PowerPhotos license was not confirmed.

## 2. Duplicate vs. similar detection (thresholds, user-adjustable similarity, time grouping)

### Takeaway
Mac pro tools (PhotoSweeper, Duplicate Photos Fixer, PowerPhotos) expose user-adjustable similarity: sliders, comparison options and capture-time constraints. Consumer iOS apps (Gemini/CleanMyPhone, Cleanup, Clever Cleaner) hide the thresholds and present "Duplicates" and "Similar" buckets with an auto-picked "Best". None of the sources disclose a numeric threshold.

### Cited Findings
- **Gemini Photos/CleanMyPhone:** "Similar" covers identical or nearly identical photos, "usually taken seconds apart or from slightly different angles". Screenshots, blurry shots and text photos go into a separate "Clutter" category. Thresholds are not user-adjustable per the FAQ. — [MacPaw FAQ](https://macpaw.com/support/gemini-photos/faq)
- A 2018 9to5Mac review describes Gemini Photos' "smart machine learning algorithm" grouping duplicates and similar photos. — [9to5Mac](https://9to5mac.com/2018/05/22/gemini-photos-macpaw-iphone/)
- **Gemini 2 (Mac):** It finds duplicate photos in the Photos library and detects "pictures that are similar, but not identical", which MacPaw says works "particularly well with photos". — [Mac App Store](https://apps.apple.com/app/id1090488118)
- **PhotoSweeper:** It analyzes "content, composition, and capture time" and offers adjustable sensitivity "from identical copies to burst shots and edits". Users report it finds rotated or resized duplicates, and it has an option to match identical color balance. — [Mac App Store](https://apps.apple.com/us/app/photosweeper/id463362050)
- **Duplicate Photos Fixer (Systweak):** A "Matching level" slider finds more similar/duplicate images as you move it left to right. The help page does not separate "exact" and "similar" modes. — [DPF user guide: scan settings](http://www.duplicatephotosfixer.com/user-guide/scan-settings/)
- **PowerPhotos:** "Find Duplicates" offers "a lot of controls for refining what you consider to be a copy". — [Apple Community](https://discussions-jp-prz.apple.com/thread/256183600); [Six Colors sponsor 2025](https://sixcolors.com/sponsor/2025/01/powerphotos-the-ultimate-toolbox-for-photos-on-the-mac-merge-or-split-photos-libraries-and-eliminate-duplicate-photos/)
- **Cleanup (Codeway):** "Instantly detect and delete duplicate photos" plus "Smart grouping for similar photos, with 'Best' marked". — [App Store](https://apps.apple.com/us/app/id1510944943)
- **Clever Cleaner:** The "Similars" module groups duplicates and similar photos and marks a "Best Shot" after "careful AI scan". A CleverFiles-hosted comparison claims fewer false positives than rivals, but that is not independent. — [App Store](https://apps.apple.com/us/app/-/id1666645584); [CleverFiles how-to](https://www.cleverfiles.com/howto/best-iphone-photo-organizer-apps.html)
- **Reference point for thresholds:** Synology PhotosSimilar documents a perceptual-hash Hamming distance of 0-15 for near-identical images. This is a different product, used here only as a published example of a threshold. — [Synology blog](https://blog.synology.com/photossimilar/)

### Inferences
- For a Mac-first app, a two-tier model (exact/near-exact duplicates vs. "similar/burst" groups bounded by capture-time windows) with an advanced sensitivity slider matches pro-user expectations set by PhotoSweeper and DPF. Consumer simplicity (hidden threshold) matches Gemini/Cleanup.

### Gaps
- No vendor discloses numeric thresholds, hashing methods, or capture-time window lengths for grouping.
- Whether DPF and PhotoSweeper offer explicit time-interval or GPS constraints was not confirmed. The DPF page didn't mention them.

## 3. Best-shot selection: signals used and whether reasoning is shown

### Takeaway
Most competitors pick the "best" with simple, explainable heuristics: edits, favorites, face-detection data (Gemini), or resolution/size/date/metadata/folder priority rules (DPF, PhotoSweeper's classic rules). PhotoSweeper is the notable exception. It now has an AI "Quality Score" badge per photo that can drive Auto Mark and "shows reasons", making it the closest existing analogue to an explainable best-shot picker. No competitor source documents eyes-open, smile, or blur scoring explicitly.

### Cited Findings
- **Gemini Photos/CleanMyPhone:** It marks one photo per Similar set as "Best Result" using "advanced algorithms that consider:" three things, quoted verbatim: "Edits made to photos", "Whether a photo is marked as a favorite" and "Face detection data". Favorites are never auto-selected for removal. — [MacPaw FAQ](https://macpaw.com/support/gemini-photos/faq)
- Version 2.9.0 "highlights the best photo in a group of similar shots". — [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- User criticism: a MacRumors forum user complained the "best pick" chose photos where the kids "weren't smiling as good". MacStories noted "some false-positives". — [MacRumors forum](https://forums.macrumors.com/threads/gemini-mac-app-now-on-ios-its-not-good.2119907/); [MacStories](https://www.macstories.net/reviews/gemini-photos-declutters-your-photo-library/)
- **PhotoSweeper:**
  - Auto Mark selects the best image in each group automatically.
  - Its rules are customizable and priority-ordered, with folder priority among them.
  - It has an AI-based "Quality Score" that shows a visual badge on each photo and can drive Auto Mark. Its modes are "keep one per group" or "mark only weaker photos", "with reasons shown".
  - A user notes that the default rules favor a higher megapixel count. — [Mac App Store](https://apps.apple.com/us/app/photosweeper/id463362050)
- **Duplicate Photos Fixer:** Its "Selection Assistant" applies priority-ordered rules. Each rule marks the weaker image:
  - Resolution: mark smaller
  - File size: mark smaller
  - Capture date: mark earlier
  - Metadata: mark images without metadata
  - Dimensions: mark smaller
  - Folder priority

  Users can also set file-format priority and protect folders. — [DPF scan settings](http://www.duplicatephotosfixer.com/user-guide/scan-settings/)
- **Cleanup:** marks "Best" in similar groups. The signals are not disclosed. — [App Store](https://apps.apple.com/us/app/id1510944943)
- **Clever Cleaner:** marks "Best Shot" via "AI scan". The signals are not disclosed. One App Store user claims it is right ≥95% of the time, which is an anecdote. — [App Store](https://apps.apple.com/us/app/-/id1666645584); [FossBytes](https://fossbytes.com/clever-cleaner-for-iphone-review-100-free-ad-free-ios-cleaner-app/)
- **Apple Photos Duplicates merge:** Per a user quoting the prompt, Photos "will automatically select the photo with the largest dimensions or size to preserve quality". This is not documented by Apple. — [Apple Community](https://discussions.apple.com/thread/256021424)

### Inferences
- There is a clear differentiation opportunity: combine perceptual quality (Vision aesthetics score, face capture quality, blur) with library signals (favorite, edited, in albums, has keywords/captions, resolution). Then **show the reason** per pick ("sharper, eyes open, favorited"). Only PhotoSweeper currently surfaces reasons, and it is a pro/folder-oriented tool.
- Gemini's reliance on edits, favorites and face detection, plus the user complaints about smiles, implies that expression quality is not well modeled by the incumbents.

### Gaps
- Whether PhotoSweeper's Quality Score uses Apple Vision aesthetics or its own model is not disclosed.
- No source confirmed eyes-open, smile, or blur scoring in any listed competitor.
- Gemini 2 (Mac) best-pick logic for similar photos was not retrieved.

## 4. Handling of Live Photos, bursts, RAW+JPEG, edits, favorites, albums, Shared Library; metadata merge

### Takeaway
Metadata merge (albums, keywords, captions, favorites folded into the survivor) is largely undocumented among competitors. Apple's own merge is the de facto reference, and even its album-membership behavior is unclear to users. Favorites protection (Gemini) and "move to an album instead of delete" (PhotoSweeper) are the main documented safety patterns. Explicit, documented metadata merge would be a differentiator.

### Cited Findings
- **Gemini/CleanMyPhone:**
  - Favorites are never auto-selected for removal.
  - Bursts are excluded from the "Other" category, with no further detail.
  - Live Photos can be previewed by touch-and-hold.
  - The listing advertises one-tap Live Photo to still conversion. v2.8.4 preserves HDR metadata.

  — [MacPaw FAQ](https://macpaw.com/support/gemini-photos/faq); [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- **Cleanup:** a 2025 review mentions a "Live Photo to still photo conversion tool". — [App Store](https://apps.apple.com/us/app/id1510944943)
- **PhotoSweeper:**
  - Works with Apple Photos, Lightroom Classic, Capture One, folders, external drives and NAS.
  - Reads XMP sidecars and DNG files, and supports RAW/JPEG/HEIC/PNG/TIFF.
  - Marked photos go to the Trash, get a "Rejected" flag in Lightroom, or are moved to a special album in Photos. Nothing is permanently erased.
  - RAW+JPEG pair handling is not documented.

  — [Mac App Store](https://apps.apple.com/us/app/photosweeper/id463362050)
- **PowerPhotos:** It copies photos (original and edited versions) "along with their metadata" between libraries. An Apple Community answer describes a merge that carries metadata onto the surviving photo, but does not confirm that PowerPhotos does this for duplicates. — [Apple Community](https://discussions-jp-prz.apple.com/thread/256183600); [Macworld](https://www.macworld.com/article/226864/powerphotos-11-review-now-with-library-merges-album-copy-and-search-across-libraries.html)
- **PowerPhotos 3** on macOS Sonoma+ is required to merge optimized iCloud libraries, per an Apple Community post. — [Apple Community](https://discussions-jp-prz.apple.com/thread/256183600)
- **Apple Duplicates and iCloud Shared Photo Library:** set the Library pop-up to "Both Libraries" to see duplicates across personal and shared libraries. — [Apple Support: Photos for Mac](https://support.apple.com/guide/photos/merge-duplicate-photos-and-videos-pht5a3157c1d/mac)
- **Apple merge and album membership:** this is unclear. A forum answer says merged photos should remain in their albums, while other users worry the kept copy isn't the album one. Apple's page doesn't address albums, keywords or captions. — [Apple Community](https://discussions.apple.com/thread/255735331); [Apple Support](https://support.apple.com/guide/photos/merge-duplicate-photos-and-videos-pht5a3157c1d/mac)

### Inferences
- PhotoKit on iOS/macOS does not expose keyword/caption writes in the same way Photos.app does. That may explain why third-party iOS cleaners don't advertise metadata merge, though this was not verified here. Mac-first apps can script Photos or use the library more directly (PowerPhotos-style), which is a potential Mac-first advantage.

### Gaps
- No source confirmed how any competitor treats RAW+JPEG pairs, edited versions (original vs. adjusted), or Shared Library assets when deleting.
- PowerPhotos' duplicate-merge metadata semantics were not confirmed. The Fat Cat help URL tried (fatcatsoftware.com/powerphotos/help/) returned 404.

## 5. On-device vs. cloud processing and privacy

### Takeaway
Gemini Photos explicitly processes on-device with no upload. PhotoSweeper declares "Data Not Collected". Both iOS subscription apps (Gemini/CleanMyPhone and Cleanup) nonetheless carry "Used to Track You" privacy labels covering identifiers and usage data for advertising and analytics.

### Cited Findings
- Gemini Photos "works locally on your iPhone; your photos are never uploaded or shared". It needs no internet and sends only anonymous technical logs. — [MacPaw FAQ](https://macpaw.com/support/gemini-photos/faq)
- The Gemini/CleanMyPhone privacy label lists "Used to track you: Identifiers, Usage Data". Its purposes include third-party advertising and developer marketing. — [App Store](https://apps.apple.com/us/app/gemini-photos-gallery-cleaner/id1277110040)
- The Cleanup privacy label says "Used to Track You: Purchases, Identifiers, Usage Data". Email and User ID are linked to you. This contradicts the description's "No tracking". — [App Store](https://apps.apple.com/us/app/id1510944943)
- PhotoSweeper's developer reports that it collects no data (self-reported). — [Mac App Store](https://apps.apple.com/us/app/photosweeper/id463362050)

### Inferences
- "On-device, zero tracking, no account" is a credible and checkable differentiator against the iOS cleaner majority.

### Gaps
- Privacy labels for Clever Cleaner, DPF, Gemini 2 and PowerPhotos were not retrieved.

## 6. UX patterns and iCloud storage reporting

### Takeaway
The common UX is a scan, then category buckets (Duplicates / Similar / Screenshots / Clutter / Live Photos / Videos), then groups with an auto-selected "Best", then bulk delete, relying on Photos' 30-day Recently Deleted for undo. Swipe-to-review appears in newer iOS apps. No source showed any competitor estimating iCloud-specific storage freed.

### Cited Findings
- **Gemini/CleanMyPhone:** Category buckets (Similar, Clutter, Other). Deleted items go to Photos > Recently Deleted for 30 days, with Recover / Recover All. — [MacPaw FAQ](https://macpaw.com/support/gemini-photos/faq)
- **Cleanup:** "Nothing is removed without your approval". There is a final review screen after each cleaning session. Reviews complain about batch sizing in photo review and crashes. — [App Store](https://apps.apple.com/us/app/id1510944943)
- **PhotoSweeper:** Review all marked photos before deleting. In Photos it can move rejects to a special album instead of deleting them. — [Mac App Store](https://apps.apple.com/us/app/photosweeper/id463362050)
- **Apple Photos Duplicates:** Merged extras go to Recently Deleted and are recoverable for 30 days. — [Apple Support](https://support.apple.com/guide/photos/merge-duplicate-photos-and-videos-pht5a3157c1d/mac)
- Swipe-style cleanup apps (e.g. "Clearo - Swipe Photo Clean AI") are an emerging iOS pattern. — [App Store](https://apps.apple.com/us/app/clearo-%EC%8A%A4%EC%99%80%EC%9D%B4%ED%94%84-%EC%82%AC%EC%A7%84-%EC%A0%95%EB%A6%AC-ai/id6475723735)

### Inferences
- Reporting "iCloud storage you'll free" (accounting for Recently Deleted retention and optimized-storage originals) appears to be an unoccupied niche based on the sources reviewed.

### Gaps
- No source confirmed whether any competitor reports iCloud-specific savings vs. local savings. It was not explicitly searched.
- Gemini 2's Mac UX for Photos-library similar photos was not retrieved.

## 7. Apple's built-in Photos "Duplicates" album: what it detects and misses

### Takeaway
Apple's Duplicates album (Photos for Mac on Ventura+, iOS 16+) finds exact copies and "near-exact" duplicates. Those include the same image at different resolution, format or metadata, and intentional copies or edits. It does not group merely similar shots or bursts, and it has no aesthetic best-pick. Apple documents almost nothing about its criteria, and forum users report it sometimes keeps the "wrong" copy.

### Cited Findings
- Duplicates appear automatically in the Duplicates collection under Utilities. Detection may take time on large libraries. Merge keeps "one original photo or video" in place and moves the others to Recently Deleted (30 days). Apple does not define what counts as a duplicate or how the kept copy is chosen. — [Apple Support: Photos for Mac](https://support.apple.com/guide/photos/merge-duplicate-photos-and-videos-pht5a3157c1d/mac)
- Users report the album lists two kinds of match, identical image files and "similar" photos (e.g. differing resolution or comments). Merge dialogs offer "Merge Exact Copies only" vs. "Merge N Items". — [Apple Community](https://discussions.apple.com/thread/255987265); [Apple Community](https://discussions-jp-prz.apple.com/thread/254370786)
- The kept copy is reportedly the one with the largest dimensions or file size, per a user quoting the prompt. — [Apple Community](https://discussions.apple.com/thread/256021424)
- There is no way to mark a pair as "not duplicates" (2022 forum reply). Users report Photos removing the "wrong" duplicate. — [Apple Community](https://discussions-jp-prz.apple.com/thread/254342142); [Apple Community](https://discussions-jp-prz.apple.com/thread/255557484)
- MacRumors how-to on finding and merging duplicates in macOS. — [MacRumors](https://www.macrumors.com/how-to/find-duplicate-photos-mac)
- Shared Library support: set "Both Libraries" to see cross-library duplicates. — [Apple Support](https://support.apple.com/guide/photos/merge-duplicate-photos-and-videos-pht5a3157c1d/mac)

### Inferences
- Apple's "similar" here means near-identical content (re-saves, resizes, metadata differences), not burst or near-shot similarity. Burst/similar-shot culling with quality ranking is the gap third parties fill. The sources describe only re-encoded or resized "similar" items, which is consistent with this reading.

### Gaps
- No official Apple statement on the matching algorithm, or on whether albums, keywords or captions are unioned into the kept copy on merge.
- Whether iOS 18/26 or macOS 15/26/27 changed Duplicates behavior was not verified. Apple's page has a version selector through macOS 27 but states no changes.

## 8. Published technical approaches to best-shot selection

### Takeaway
Apple's Vision framework provides a ready on-device aesthetic scorer, `CalculateImageAestheticsScoresRequest` / `VNCalculateImageAestheticsScoresRequest` (iOS 18 / macOS 15 / visionOS 2+). It returns `overallScore` in [-1, 1] and an `isUtility` flag. This, combined with face capture quality and blur metrics, is a practical building block for an explainable best-shot ranker.

### Cited Findings
- `CalculateImageAestheticsScoresRequest` "analyzes an image for aesthetically pleasing attributes". Minimum platforms are iOS 18, macOS 15 and visionOS 2. — [Apple Developer](https://developer.apple.com/documentation/vision/calculateimageaestheticsscoresrequest.md)
- `isUtility` marks images that "aren't necessarily poor in quality but may lack memorable or exciting content", e.g. screenshots and documents. — [Apple Developer: isUtility](https://developer.apple.com/tutorials/data/documentation/vision/vnimageaestheticsscoresobservation/isutility.md); [docs.rs apple-vision binding](https://docs.rs/crate/apple-vision/0.16.7/source/src/aesthetics/mod.rs)
- `overallScore` combines aesthetic, failure and utility labels, ranging from -1 (undesirable) to 1 (most desirable). Developers have asked about the score range in practice, and one reported identical scores on the Xcode 16 beta simulator, so test on device. — [Apple Dev Forums: score range](https://developer.apple.com/forums/thread/781561); [Apple Dev Forums](https://developer.apple.com/forums/thread/758847); [Create with Swift tutorial](https://createwithswift.com/scoring-the-aesthetics-of-an-image-with-the-vision-framework)
- Perceptual-hash distance thresholds (e.g. Hamming 0-15) are a published approach for near-duplicate grouping. — [Synology](https://blog.synology.com/photossimilar/)

### Inferences
- A suggested ranking stack for the planned app, uniting what competitors use piecemeal:
  1. Group by time window plus a feature-print/perceptual-hash distance.
  2. Score each photo by Vision aesthetics, face capture quality (per face, minimum across faces), a blur/sharpness metric, and resolution.
  3. Apply library priors: favorited, edited, in albums, has keywords/captions, shared.
  4. Show the top contributing reasons.

### Gaps
- `VNDetectFaceCaptureQualityRequest` was not fetched or cited in this session. From background knowledge it exists since iOS 13 / macOS 10.15 and was shown at WWDC19 for picking the best face shot; verify at developer.apple.com before relying on this.
- Google Photos "Top Shot" / Pixel "Best Take", and Apple's own Photos burst "key photo" selection logic, were not researched here (no sources fetched).
- `VNGenerateImageFeaturePrintRequest` (Vision image similarity) was not sourced in this session. It is likely relevant for grouping; verify.
