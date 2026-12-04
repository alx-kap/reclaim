# Swipe-to-cull apps, AI photo cleaners, and platform "free up space" tools (as of early Dec 2026)

Research date: 2026-12-03. Most sources are third-party roundups, and several are written by competing app developers (flagged as **[COI]**). Prices vary by region and A/B paywall test, so treat every price as a snapshot.

## Which products exist? (landscape, incl. Mac-native entrants)

### Takeaway
Swipewipe (MWM-owned) and Slidebox are the main swipe apps. They are followed by MWM's Picnic, utility-style cleaners (Cleanup, Clever Cleaner, CleanMyPhone) and a long tail of 2025–26 clones. Some of those clones are now Mac-native (SwipePhotos, SwipeClean, Vision AI: Photo Cleaner, open-source PhotoKit tools). Google and Apple are moving the platforms themselves toward swipe-style and AI-assisted cleanup.

### Cited Findings
**Swipe-first apps (iPhone-centric)**
- **Swipewipe**: built by Adam O'Kane's studio Afternoon Products and launched on the App Store in March 2022. MWM became its publisher in Oct 2022, it reached Android in Sept 2023, and MWM acquired it in June 2024 (called MWM's largest acquisition at the time). — [Swipewipe story](https://swipewipe.com/story); [daily.dev / TechCrunch-sourced](https://daily.dev/posts/gen-z-photos-app-swipewipe-sells-to-french-publisher-mwm-in-its-largest-acquisition-to-date-9vfbug5l2)
- Swipewipe runs on iPhone, iPad, Apple Vision and Android. There is no Mac version. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps); [Swipewipe story](https://swipewipe.com/story)
- **Slidebox**: iPhone, iPad and Android. It is album-focused: swipe up to trash, tap to file into albums. It is an App Store Editors' Choice with 4.8 stars. — [App Store](https://apps.apple.com/us/app/-/id984305203); [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps); [Odoa roundup [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Picnic ("Photo Organizer: Picnic" / "Picnic: Clean Up Storage")**: an MWM app (App Store id 6450713784) that is positioned more as an organizer/curator than a pure cleaner. — [MWM listing](https://mwm.ai/apps/photo-organizer-picnic/6450713784); [App Store UK](https://apps.apple.com/gb/app/picnic-clean-up-storage/id6450713784)
- **Swipli** (Zappira): iPhone and Android. It offers a monthly keep/delete review, undo, a review step before deletion, and duplicate/similar checks. — [Zappira [COI]](https://zappira.com/best-swipe-photo-cleaner-apps-iphone/)
- **Long tail of clones**: "Swipe & Delete – Photo Cleaner", "Photo Cleaner – Swipe & Sort" (which works only on photos stored locally), "Photo Cleaner – Swipe", "Swype Photo Cleaner" (DB Labs) and Odoa. — [App Store: Swipe & Delete](https://apps.apple.com/app/id6508167708); [App Store: Swipe & Sort](https://apps.apple.com/us/app/-/id1603692402); [App Store: Photo Cleaner – Swipe](https://apps.apple.com/us/app/id6463396770); [DB Labs [COI]](https://dblabsapps.com/blog/best-photo-cleaner-apps-iphone-2026/); [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)

**Utility / "AI cleaner" apps**
- **Cleanup** (iOS 15+): video compression, ads and deletion caps on the free tier, about 700,000 US ratings. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **Clever Cleaner** (iPhone iOS 16+; iPad/Mac in compatibility mode only): unlimited free swipe mode, on-device similar-photo finder with a "Best Shot" per group, Live Photo conversion, video compression. 4.8 stars from 80k+ ratings. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps); [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **CleanMyPhone** (iOS 17+): duplicates, similar, blurry and screenshot detection, plus contact merging, email cleanup and video compression. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **Newer "on-device AI" entrants (vendor pages only, claims unverified)**:
  - Tidy (iOS/Android, "New in 2026"): flags blurry, duplicate and unnecessary photos, plus screenshots. — [tidy.gallery](https://tidy.gallery/)
  - CLEANR AI (iPhone): duplicates, blurry, large files, forgotten screenshots, no cloud upload. — [cleanrai.app](https://cleanrai.app/)
  - LuminaClean (blur detection via on-device ML). — [luminaclean.app](https://luminaclean.app/blog/find-remove-blurry-photos-iphone.html)

**Mac-native entrants (most relevant to a Mac-first product)**
- **SwipePhotos**: native iPhone, iPad and Mac in one purchase. It reads Apple Photos via PhotoKit and processes on-device. The Mac app has keyboard review (Y keep / X delete / C undo) and needs macOS 15+. It offers month/album-scoped sessions, on-device burst "stacks", and duplicate and screenshot hubs. There is no album filing or video compression and no Android version. — [swipephotos.com/mac](https://www.swipephotos.com/mac); [Mac cleaner page](https://www.swipephotos.com/clean/mac-photo-cleaner); [compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps); [App Store](https://apps.apple.com/us/app/swipephotos-photo-cleaner/id6765640303)
- **SwipeClean**: free on Mac and iPhone. Swipe right keeps, swipe left marks; "nothing is deleted until you confirm in one batch at the end." The Mac version needs macOS 26+. — [App Store (Mac)](https://apps.apple.com/id/app/swipeclean-photo-cleaner/id6756878406?platform=mac)
- **Vision AI: Photo Cleaner (Mac)**: finds duplicate, blurry and unwanted media. It scans the Photos Library, Mac folders, iCloud Drive and Google Drive/Dropbox/OneDrive-synced folders, all with on-device analysis. — [AlternativeTo](https://alternativeto.net/software/vision-ai-photo-cleaner/about/)
- **Open source**:
  - OpenPhotoCleaner: swipe on iPhone, arrow keys on Mac, SwiftUI and PhotoKit only, no ads or analytics. — [GitHub](https://github.com/minsikpaul92/OpenPhotoCleaner)
  - alastorid/PhotoCleaner: a macOS app that scores the Photos library with Apple's on-device Vision aesthetics model to surface photos you "never wanted". PhotoKit in and out, nothing leaves the Mac. — [GitHub](https://github.com/alastorid/PhotoCleaner)
- **PhotoSweeper** (older paid Mac duplicate/similar finder): sends rejects to Trash, a Lightroom "Rejected" flag, or a special Photos album. — [App Store](https://apps.apple.com/us/app/photosweeper/id463362050)

### Inferences
- The Mac swipe-cleaner niche was nearly empty before 2025. By late 2026 it has at least two native commercial apps (SwipePhotos, SwipeClean) and open-source PhotoKit clones. A Mac-first entrant is not alone, but incumbents like Swipewipe and Slidebox still have no Mac app.
- The category is crowded with SEO "best of" pages written by competing developers, so marketing must win on something other than search content alone.

### Gaps
- No reliable sources found for **Kept, Sortee, Hapi, Flic, "Clean Swipe", "Photo Swiper"**. Searches returned nothing usable, so their existence, pricing and features are unverified.
- No Hacker News "Show HN" thread for a swipe photo cleaner surfaced. No Product Hunt data was retrieved.
- No current App Store chart positions were retrieved.

## Platform, pricing model and paywall aggressiveness

### Takeaway
Weekly subscriptions ($4–$10/week) with hard free-tier caps are the norm, especially in MWM and Codeway-style utility apps. The clearest gaps are a one-time or lifetime option and a free tier that actually works (Clever Cleaner's unlimited free swipe, SwipeClean free). Prices vary by region and A/B test.

### Cited Findings
- **Swipewipe**:
  - Free download. Swipewipe+ weekly plans run $3.99–$9.99 and $29.99/year (US, checked Nov 16, 2026). — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
  - The free tier has daily swipe caps, ads and month-completion wait timers. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
  - Ads appear about every sixth photo in the free tier. — [search summary of zappira/top-apps-list roundups](https://top-apps-list.com/articles/best-swipe-to-delete-photo-apps-iphone/)
  - The US listing shows about 10 IAP options at once, and the paywall depends on region and pricing test. — [Favvy review](https://www.favvyapp.com/en/blog/swipewipe-review)
- **Slidebox**:
  - Price figures conflict. One source lists $1.99/week, $4.99/month or $49.99/year plus a one-time unlock; the free tier covers recent photos only, needs a subscription beyond about 1 year old, and shows ads. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
  - Another lists lifetime $29.99–49.99 and yearly $19.99–29.99, free with ads. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
  - The App Store listing shows a $4.99 one-time unlock plus subscriptions. — [App Store](https://apps.apple.com/us/app/-/id984305203)
- **Picnic**:
  - Subscription. The free tier is capped by daily sorts, but sources conflict on the number: 250/day per one review site, 100/day per a comparison guide. — [search summary of review sites](https://get.sorted.app/guides/swipe-to-delete-photos-app/)
  - Described as costlier than several rivals. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Clever Cleaner**:
  - Premium is $6.99/week with a 3-day trial. Lifetime price conflicts: $19.99 (US, checked Dec 2, 2026) per [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/) vs $39.99 (Aug 2026) per [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps).
  - Free swipe mode is unlimited and ad-free. Extra tools have had daily limits since 2026. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **CleanMyPhone**:
  - About $7.99–9.99/month or $36.99/year with a 3-day trial; lifetime reportedly about $44.99. The free tier is "reportedly close to empty." — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps); [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Cleanup**: weekly $5.95–$11.99, $29.99/year, free tier with ads and deletion caps. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **SwipePhotos**: one collection is free to swipe, but deleting requires purchase. Weekly, yearly or lifetime plans; one purchase covers iPhone, iPad and Mac. No ads, no wait timers. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **Odoa**: weekly or annual subscription. The free tier covers current and recent months, no ads. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **SwipeClean**: listed as free on Mac and iPhone. — [App Store](https://apps.apple.com/id/app/swipeclean-photo-cleaner/id6756878406?platform=mac)

### Inferences
- A Mac-first app sold as a one-time purchase or a transparent annual plan, with no weekly plans, would stand out against the category's main complaint (see reviews section). Weekly pricing fits poorly with a task many users do once.
- Gating deletion (SwipePhotos) or gating older months (Slidebox) are the two common paywall points. Gating by "GB freed" is an alternative not observed in any source.

### Gaps
- No primary-source (App Store) confirmation of current Picnic, Cleanup or CleanMyPhone prices. The figures come from competitor roundups.

## Core features and categories surfaced

### Takeaway
Swipe apps organize review by **time** (month, On This Day, random, recents). Utility cleaners organize by **category**: duplicates, similar, screenshots, large videos, blurry, Live Photos, video compression. Few apps lead with documents, receipts, memes or pocket shots.

### Cited Findings
- **Swipewipe**:
  - Each month becomes a to-do list. The home screen shows On This Day, Recents, Random and each month, with finished months crossed out. — [Swipewipe story](https://swipewipe.com/story)
  - Adds bookmarks for "decide later", OnThisDay prompts and a photo/travel map. — [Zappira [COI]](https://zappira.com/best-swipe-photo-cleaner-apps-iphone/); [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
  - Reportedly adds "AI enhancement for old or blurry shots"; where it processes is not stated. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Slidebox**: swipe-to-trash, one-tap album sorting that maps to Apple Photos albums, favorites, similar-photo comparison. — [Zappira [COI]](https://zappira.com/best-swipe-photo-cleaner-apps-iphone/)
- **Clever Cleaner**: duplicates, similar shots, screenshots, large videos, Live Photo conversion (to still images), video compression. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **CleanMyPhone**: duplicates, similar, blurred, screenshots. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Odoa**: duplicates/similar, screenshots, videos, selfies, by file size, by month, by place. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **SwipePhotos**: month and album sessions, burst stacks, duplicate and screenshot hubs. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **Apple built-ins**:
  - The Duplicates album lives under Photos > Utilities, and merging keeps the highest-quality copy. Sources conflict on whether it catches only exact copies or also near-identical bursts on iOS 26. — [iGeeksBlog](https://www.igeeksblog.com/how-to-delete-duplicate-photos-on-iphone-ipad/); [LuminaClean [COI]](https://luminaclean.app/blog/delete-duplicate-photos-iphone.html)
  - The iPhone Photos app has no built-in blurry-photo filter. — [LuminaClean [COI]](https://luminaclean.app/blog/find-remove-blurry-photos-iphone.html)
  - iOS 27 adds two Utilities folders, "Captured by Me" and "Identity Documents". — [iDownloadBlog](https://www.idownloadblog.com/2026/09/18/new-photos-app-features-ios-27/) (via search summary)
- **Google Photos / Google One storage manager**: surfaces items to delete "like blurry photos, screenshots, and large videos" (examples, not a full list). — [Google Help](https://support.google.com/photos/answer/10100180)
- **Google Photos Clutter filter**: app-only (not web), showing random photos and screenshots Google judges unnecessary. — [MakeUseOf](https://www.makeuseof.com/google-photos-storage-cleanup-tricks/) (via search summary)

### Inferences
- Gap to exploit: no mainstream app combines swiping by time with **category queues sorted by bytes** (largest videos first, RAW+JPEG pairs, Live Photo video halves, screen recordings, documents/receipts). On a Mac, reading byte sizes from PhotoKit resources is feasible.

### Gaps
- Specific "receipts", "memes" or "pocket shot" detection was claimed only in Google's unreleased Ask Photos prompts. No iOS app source confirmed those categories.
- Could not verify whether Apple's Duplicates album detects near-duplicates in iOS 26 or 27. The official Apple guide page ([merge duplicates](https://support.apple.com/guide/iphone/merge-duplicate-photos-and-videos-iph1978d9c23/ios)) did not render in fetch.

## Gamification, UX patterns and undo safety

### Takeaway
Swipe left/right (or up) is now universal, and even Google's own storage manager uses it. The common hooks are month checklists, On This Day, streaks and "decide later" bookmarks. Safety relies almost entirely on a batch-confirm step plus Apple's 30-day Recently Deleted.

### Cited Findings
- **Swipewipe**:
  - Streaks and monthly progress. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
  - Months are crossed off when done. — [Swipewipe story](https://swipewipe.com/story)
  - Wait timers after finishing a month, on the free tier. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- **Slidebox**: per its FAQ, marking a photo as trash is separate from confirming deletion, and undo is documented. — [Zappira [COI]](https://zappira.com/best-swipe-photo-cleaner-apps-iphone/)
- **Swipli**: undo per swipe plus a review step before deletion. — [Zappira [COI]](https://zappira.com/best-swipe-photo-cleaner-apps-iphone/)
- **SwipeClean**: "Nothing is deleted until you confirm in one batch at the end." — [App Store](https://apps.apple.com/id/app/swipeclean-photo-cleaner/id6756878406?platform=mac)
- **SwipePhotos Mac**: keyboard-driven, with C to undo. — [swipephotos.com/mac](https://www.swipephotos.com/mac)
- **All PhotoKit apps** delete through Apple Photos, so items go to Recently Deleted for 30 days. With iCloud Photos on, a deletion syncs to every device on the account. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps); [Zappira [COI]](https://zappira.com/best-swipe-photo-cleaner-apps-iphone/)
- **Picnic user feedback**:
  - One reviewer said it felt like a game and that they cleared at least 20 GB.
  - Another said swiping became tiring after about 20 minutes.
  - A glitch was reported where a swipe applied to the next photo instead of the current one.
  - — [App Store reviews](https://apps.apple.com/us/app/photo-organizer-picnic/id6450713784?see-all=reviews&platform=iphone) (via search summary)
- **Google One storage manager** (covers Photos, Drive, Gmail):
  - Swipe right to mark for deletion, swipe left to keep, then Review, then Move to trash or Permanently delete.
  - Photos items go to trash for 30 days; Drive and Gmail deletions there are permanent.
  - A banner shows how much you must clean up, but only when you are over quota.
  - — [Google Help](https://support.google.com/photos/answer/10100180)
  - Note that Google's swipe direction (right = delete) is the **opposite** of Swipewipe's convention (left = delete). — [Swipewipe story](https://swipewipe.com/story)
- **Google Ask Photos bulk cleanup** (in development; Google Photos v8.0 APK teardown by Android Authority, reported Nov 5, 2026):
  - Gathers clutter and shows how much Google One storage you would reclaim.
  - Uses "Looks good / Edit selection / Continue" confirmation, and deletions go to Trash.
  - — [Chrome Unboxed](https://chromeunboxed.com/google-photos-may-soon-let-you-clean-up-years-of-storage-clutter-with-a-single-prompt/)

### Inferences
- The fact that Google adopted swipe triage in its own storage manager validates the pattern. It also means the pattern alone is no longer a moat.
- A "GB freed" progress meter was not documented for any third-party app in the sources I found. Google's upcoming "storage you'd reclaim" preview suggests this will become an expected feature.
- The tiredness and "wrong photo" complaints argue for keyboard-first review on Mac, an undo stack, and batch confirmation.

### Gaps
- No source documented a lifetime "GB freed" counter or a recurring monthly-review notification in specific third-party apps.

## Do they show iCloud-specific storage savings?

### Takeaway
No third-party app in the sources claims to show *iCloud* quota savings. They act on the Photos library, and savings reach iCloud only indirectly through sync and the expiry of Recently Deleted. This is a clear gap for a product built around iCloud storage.

### Cited Findings
- None of the six apps in the Odoa test made any described iCloud storage claim. Slidebox simply syncs changes through Photos/iCloud. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- The SwipePhotos comparison mentions no iCloud storage display for any app. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- Third-party guides conflict on whether Recently Deleted items count against iCloud quota during the 30-day window. — [Apple Headlines](https://www.appleheadlines.com/icloud-storage-full/); [PhotoTri](https://phototri.com/blog/free-up-icloud-storage/); [Support Your Tech](https://www.supportyourtech.com/iphone/how-to-free-up-icloud-storage/)
- "Optimize iPhone Storage" frees space on the device, not in iCloud. — [PhotoTri](https://phototri.com/blog/free-up-space-iphone/)
- **iOS 27 change (secondhand)**: permanent shared albums now count toward iCloud storage, where previously they did not. iOS 27 also adds temporary 30-day shared albums and an "upload immediately" iCloud Photos setting. — search summary of [iDownloadBlog](https://www.idownloadblog.com/2026/09/18/new-photos-app-features-ios-27/) / [iTechify](https://www.itechify.com/2026/11/06/ios-27-photos-app-new-features/). The iGeeksBlog iOS 27 article mentions full-resolution Shared Albums but **not** the quota change, so this is not confirmed by Apple. — [iGeeksBlog](https://www.igeeksblog.com/ios-27-photos-app-new-ai-editing-tools-clean-up/)
- **Google is the counter-example.** Its storage manager shows remaining quota, a "how long will storage last" estimate and the amount to clean up. Planned Ask Photos cleanup would show Google One storage reclaimed. — [Google Help](https://support.google.com/photos/answer/10100180); [Chrome Unboxed](https://chromeunboxed.com/google-photos-may-soon-let-you-clean-up-years-of-storage-clutter-with-a-single-prompt/)

### Inferences
- A Mac app that reports "iCloud bytes reclaimable" before deletion would answer a need that no competitor addresses. Its accuracy has to account for Recently Deleted timing and, if confirmed, the iOS 27 shared-album accounting.
- If the iOS 27 shared-album change is confirmed, it creates a new, previously invisible chunk of iCloud usage that users will want help with.

### Gaps
- No Apple primary source retrieved on iCloud quota accounting for Recently Deleted, or on the iOS 27 shared-album change.
- Could not document Apple's Settings > Apple Account > iCloud "Recommended for You" / "Review Large Attachments" flows from primary sources. One guide lists "Recommended for You" (iOS 17+) without details. — [Apple Headlines](https://www.appleheadlines.com/icloud-storage-full/)

## AI usage: on-device vs cloud, models and signals

### Takeaway
Third-party iOS and Mac cleaners overwhelmingly claim **on-device** processing, usually Apple Vision/PhotoKit similarity, aesthetics, and blur heuristics. Google is the one pushing LLM-driven cleanup (Gemini "Ask Photos"). Apple's own AI in Photos targets editing, not culling.

### Cited Findings
- Clever Cleaner uses on-device AI and marks a "Best Shot" per similar group. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- CleanMyPhone uses on-device AI to flag photos for batch approval. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- Slidebox, Picnic, SwipePhotos and Odoa are all described as on-device. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/); [swipephotos.com/mac](https://www.swipephotos.com/mac)
- The open-source alastorid/PhotoCleaner uses **Apple's on-device Vision aesthetics model** to score photos. This is concrete proof that the Vision framework can rank "photos you never wanted" on a Mac. — [GitHub](https://github.com/alastorid/PhotoCleaner)
- Vision AI: Photo Cleaner (Mac) runs on-device analysis for every scan, including iCloud Drive folders. — [AlternativeTo](https://alternativeto.net/software/vision-ai-photo-cleaner/about/)
- Tidy and CLEANR AI claim fully on-device AI (vendor claims). — [tidy.gallery](https://tidy.gallery/); [cleanrai.app](https://cleanrai.app/)
- **Apple iOS 27**: "Clean Up" was rebuilt as an object-removal *editing* tool, with Fast, High Quality and Auto modes. It reportedly uses cloud models for large jobs and on-device for small ones, and needs an iPhone 15 Pro or later. — [iGeeksBlog](https://www.igeeksblog.com/ios-27-photos-app-new-ai-editing-tools-clean-up/); [Engadget](https://www.engadget.com/2252838/how-to-use-ios-27-ai-clean-up-tool-iphone-photos/) (via search summary)
- **Apple iOS 27 duplicates**: one lower-tier source claims automatic detection and merging of duplicates, but no authoritative corroboration was found. — search summary of [iphoneislam.com](https://iphoneislam.com/language/en/2026/09/everything-new-in-the-photos-app-with-the-ios-27-update-an-ai-revolution-and-long-awaited-features/172069)
- **Google**:
  - Ask Photos (Gemini) bulk cleanup prompts are in development, e.g. "Suggest old receipts I could delete" and "Find blurry screenshots from last month". — [Chrome Unboxed](https://chromeunboxed.com/google-photos-may-soon-let-you-clean-up-years-of-storage-clutter-with-a-single-prompt/)
  - One low-quality source claims Android 17 / Google Photos uses Gemini Nano on-device for blur and screenshot detection in Manage Storage. Unverified. — [SolidAITech](https://www.solidaitech.com/2026/05/android-17-hidden-ai-photo-cleanup-gemini-nano-guide.html)
  - A "Gemini Spark mass-deletes blurry photos" claim (Sept 2026) is uncorroborated. — [guideaitools.com](https://guideaitools.com/ai-news/google-gemini-spark-photos-update/)
- **Amazon Photos**: a 2026 redesigned iOS app adds curated memories and "find photos by describing them" (natural-language search). No AI-cleanup feature was described. — [About Amazon](https://www.aboutamazon.com/news/amazon-prime/how-to-use-amazon-photos-storage)

### Inferences
- On-device is now table stakes for privacy messaging. Differentiation would come from *better signals*: Vision aesthetics scores, blur/exposure, document/receipt classification, face-less pocket shots, near-duplicate clustering. Apple Silicon Macs can run all of these over the whole library quickly.
- Google's prompt-based cleanup ("find receipts I can delete" with a reclaim preview) is the likely UX benchmark for 2027. Apple has not announced an equivalent.

### Gaps
- No source documents which specific models commercial iOS cleaners use (for example VNGenerateImageFeaturePrint or Core ML custom models).
- Could not verify Google Photos Best Take / Top Shot interplay with storage. No source retrieved this session.

## Notable user reviews and complaints

### Takeaway
Users love the speed and game-like feel of swiping and report double-digit-GB wins. The dominant complaint is aggressive weekly billing, followed by trial-to-weekly conversions, ads, caps and timers, swipe fatigue, and occasional mis-applied swipes.

### Cited Findings
- Swipewipe's weekly billing "for a task you do once" draws the most criticism. — [Favvy review](https://www.favvyapp.com/en/blog/swipewipe-review)
- A competitor blog says recurring complaints are $4.99–$6.99 every 7 days, intrusive paywalls and strict monthly swipe limits. — [swipephotocleaner.com [COI]](https://swipephotocleaner.com/blog/swipewipe-photo-cleaner-review-free-alternatives/)
- Swipewipe was criticized for the cost of its weekly pricing despite 4.7 stars across tens of thousands of reviews. Its App Store privacy label lists data "used to track you." — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Cleanup**: most complaints concern a trial that converted to a weekly Pro plan; deleting the app does not cancel it. — [Pixtide](https://pixtide.com/guides/is-cleanup-app-safe)
- Duplicate-cleaner apps attract complaints about having no clearly marked way to back out of a purchase (an aggregate of 1,220 complaints). — [App Imp](https://appimp.app/markets/duplicate-photo-cleaner-app)
- CleanMyPhone was criticized for cost and for sweeping up photos users wanted to keep. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- Slidebox was criticized for requiring a subscription for photos older than about 1 year and for being slower for pure space-freeing. — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)
- **Picnic**: users praise the fun and the GB freed (20+ GB in one review), but report fatigue after about 20 minutes and a mis-applied swipe bug. — [App Store reviews](https://apps.apple.com/us/app/photo-organizer-picnic/id6450713784?see-all=reviews&platform=iphone)
- **Google Photos**: an Android Police writer was "terrified" to let Google delete about 150 GB of local copies but called it the best thing they had done. — [Android Police](https://www.androidpolice.com/i-was-terrified-google-delete-150gb-my-videos-photos-but-best-thing-i-done/)
- Overall assessment: the evidence supports aggressive monetization, not outright fraud. — [Datalevo](https://datalevo.com/is-ai-cleaner-app-safe/) (via search summary)

### Inferences
- Trust (no weekly traps, a clear "nothing deleted until you confirm", visible undo) is a marketable differentiator, as are privacy labels with no tracking.
- Fear of deleting the wrong thing is a major emotional barrier. Previews that are explicit about what is safe and what is backed up reduce it.

### Gaps
- Direct Reddit threads (r/macapps, r/iphone) were not retrieved. The complaints above come from blogs and review aggregators, some citing Reddit indirectly.

## Business metrics (where public)

### Takeaway
Swipewipe is the only player with meaningful public metrics: 25M+ downloads and roughly $1M+/month in estimated App Store revenue. The category is clearly large and lucrative, and MWM owns both Swipewipe and Picnic.

### Cited Findings
- **Swipewipe downloads**: 100k+ (Jul 2023), 1M+ (Sept 2023), 10M+ across iOS and Android (Feb 2025), 25M+ (Aug 2026). Rated 4.7/5 from 167K+ ratings. — [Swipewipe story](https://swipewipe.com/story)
- An earlier report cited 5M+ downloads and over 1M MAU (around the time of the 2024 acquisition). — [daily.dev](https://daily.dev/posts/gen-z-photos-app-swipewipe-sells-to-french-publisher-mwm-in-its-largest-acquisition-to-date-9vfbug5l2)
- The founder (Adam O'Kane) has a revenue-share deal with MWM. — [daily.dev](https://daily.dev/posts/gen-z-photos-app-swipewipe-sells-to-french-publisher-mwm-in-its-largest-acquisition-to-date-9vfbug5l2); [Yahoo/local news](https://www.yahoo.com/news/swipewipe-app-changed-life-says-091829074.html)
- **Revenue estimates (third-party)**:
  - About 400k downloads and about $1M revenue "last month" (Sensor Tower, date unclear). — [Sensor Tower](https://app.sensortower.com/overview/1583884012?country=US)
  - $1M–$2.5M per month. — [AppSprint](https://appsprint.app/swipewipe-monthly-recurring-revenue)
  - An older figure of 200k downloads and $500k per month. — [Adapty paywall library](https://adapty.io/paywall-library/photo-cleaner-swipewipe/)
- **Ratings snapshot (US, Aug 2026)**: Clever Cleaner 4.8 (80k+), Swipewipe 4.7 (about 88k US), Cleanup about 700k ratings. — [SwipePhotos compare [COI]](https://www.swipephotos.com/compare/best-swipe-photo-apps)
- Odoa claims 100,000+ users (self-reported). — [Odoa [COI]](https://odoa.app/blog/best-photo-cleaner-apps-iphone/)

### Inferences
- MWM owning both Swipewipe and Picnic suggests a portfolio strategy in the swipe-cleaner category. Expect continued paywall A/B testing and cross-promotion.

### Gaps
- No public revenue for Slidebox, Picnic, Clever Cleaner, Cleanup or CleanMyPhone was found.
- No Mac-specific download or revenue data exists for SwipePhotos, SwipeClean or Vision AI.

## Platform tools: Google Photos, Amazon Photos, Apple

### Takeaway
Google has the most complete reclaim toolkit: a quota banner, swipe triage across Photos, Drive and Gmail, local-copy removal, and web-only irreversible recompression, with Gemini-driven cleanup coming. Amazon sidesteps the problem with unlimited photo storage for Prime. Apple offers a Duplicates album and device-side optimization, but no category triage or iCloud-savings preview.

### Cited Findings
**Google Photos / Google One**
- **Manage storage**:
  - Shows remaining storage and an estimate of how long it will last (not shown for group accounts or when you are nearly out).
  - Shows a cleanup-target banner when you are over quota.
  - Swipe review of items such as blurry photos, screenshots and large videos.
  - Pending-backup size, mobile only.
  - — [Google Help](https://support.google.com/photos/answer/10100180)
- **Pricing**: Google One 100 GB costs $1.99/month (US). — [Google Help](https://support.google.com/photos/answer/10100180)
- **"Free up space on this device"** removes local copies already backed up (one reviewer freed about 10 GB). — [MakeUseOf](https://www.makeuseof.com/google-photos-fee-up-space-android-storage/)
- **"Recover storage" (web-only)**:
  - Under Settings > Manage storage on photos.google.com, it converts previously Original-quality backups to Storage saver.
  - Photos over 16MP may be resized and high-resolution video may be reduced to 1080p.
  - Google requires confirmation that it "could not be undone".
  - About 15 GB saved per the headline (XDA, Jul 26, 2026).
  - — [XDA](https://www.xda-developers.com/flipped-one-switch-google-photos-cleared-space-without-deleting-picture/)
- **Quota accounting**: Original-quality items later compressed to Storage saver still use account storage, and High/Express backups from before June 1, 2021 do not count. — [Google Help](https://support.google.com/photos/answer/10100180)
- **Clutter filter** (app-only). — [MakeUseOf](https://www.makeuseof.com/google-photos-storage-cleanup-tricks/)
- **Photo stacking / similar grouping for duplicates**: reported but unconfirmed. — [Talk Android](https://www.talkandroid.com/518259-google-photos-adds-feature-instantly-free-up-space/)
- **Ask Photos bulk cleanup**: in development (see AI section). — [Chrome Unboxed](https://chromeunboxed.com/google-photos-may-soon-let-you-clean-up-years-of-storage-clutter-with-a-single-prompt/)

**Amazon Photos**
- Prime includes unlimited full-resolution photo storage plus 5 GB of video storage; one video upgrade is 50 GB for $0.99/month. It is for personal use only, not professional photographers. — [About Amazon](https://www.aboutamazon.com/news/amazon-prime/how-to-use-amazon-photos-storage); [BGR](https://www.bgr.com/2308731/amazon-prime-free-cloud-storage-limitations/)
- The app can remove backed-up photos and videos from the phone to free device space. — [App Store](https://apps.apple.com/us/app/amazon-photos-photo-video/id621574163)
- The 2026 redesigned iOS app adds curated memories and natural-language search; Android is "coming soon". — [About Amazon](https://www.aboutamazon.com/news/amazon-prime/how-to-use-amazon-photos-storage)

**Apple**
- **Duplicates**: the album sits in Photos > Utilities, and Merge keeps the highest-quality copy and sends the rest to Recently Deleted. — [iGeeksBlog](https://www.igeeksblog.com/how-to-delete-duplicate-photos-on-iphone-ipad/)
- **Optimize iPhone Storage** frees device space only, not iCloud. — [PhotoTri](https://phototri.com/blog/free-up-space-iphone/)
- **iOS 27 Photos (released Sept 2026)**:
  - Clean Up 2.0 for object removal (editing, not culling), RAW support for AI edits.
  - Shared Albums open to Android and Windows contributors through iCloud.com, with full-resolution Shared Albums.
  - Reportedly: permanent shared albums now count toward iCloud quota, temporary 30-day albums, an "upload immediately" option, new "Captured by Me" and "Identity Documents" Utilities, and up to 70% faster library loading.
  - — [iGeeksBlog](https://www.igeeksblog.com/ios-27-photos-app-new-ai-editing-tools-clean-up/); [iDownloadBlog](https://www.idownloadblog.com/2026/09/18/new-photos-app-features-ios-27/) (via search summary)
- **Apple's iPhone User Guide** now offers iOS 27, 26, 18, 17 and 16, confirming iOS 27 is current. — [Apple Support](https://support.apple.com/guide/iphone/merge-duplicate-photos-and-videos-iph1978d9c23/ios)

### Inferences
- Apple still lacks a "review blurry / screenshots / large videos" triage and an iCloud-savings preview, which Google has had for years. That is the core opening for a third-party Mac app.
- Google's irreversible recompression has no Apple analogue. A Mac app could offer an opt-in "re-encode large videos to HEVC / export originals then replace" flow, but it must be explicit about irreversibility.
- Amazon's unlimited photo storage is a competitor *to iCloud itself* (an offload destination) rather than a cleanup tool. An app could suggest "archive to external drive / Amazon" alongside deletion.

### Gaps
- No primary Apple docs retrieved for: the Duplicates algorithm in iOS 26/27, Settings > iCloud "Recommended for You", "Review Large Attachments" in Messages, and macOS Photos equivalents.
- Google Best Take / Top Shot storage implications not researched (no source retrieved).
- Amazon Photos' exact "free up space" flow on Android in 2026 was not confirmed.
