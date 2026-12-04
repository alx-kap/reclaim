# Tools and Built-in Features for iMessage Attachment Storage and iCloud Storage (as of Dec 2026)

Research date: 2026-12-03. Current Apple OS versions referenced by sources: iOS 27.x / macOS 27 ("Golden Gate" per the imessage-exporter README). Apple's iCloud storage support page (108922) was published 2026-09-14 and references iOS 26/27. Most third-party cleaner blogs are vendor marketing. Their claims are flagged where relevant.

## Q1: Which tools exist, and what platform and price is each?

### Takeaway
Few tools target Messages attachments specifically. They are: one tiny open-source Mac app (Detach), read-only exporters (imessage-exporter, iMazing), general Mac cleaners whose "Messages" support is mostly blog guidance (CleanMyMac, MacKeeper, DeepClean, Mole, Sweep, MacCleaner.io), and Apple's own Storage panes. I found no third-party tool that manages Messages in iCloud (the server-side copy) directly.

### Cited Findings
**Messages-specific Mac tools**
- **Detach – iMessage Cleaner** (github.com/jvsteiner/detach): native SwiftUI macOS 13+ app, MIT license, Developer ID signed. It scans `~/Library/Messages/Attachments/`, groups files by UUID folder, and filters by age, size and type (images, videos, audio, documents, plugin data). It moves files to the Trash, needs Full Disk Access, and says it works offline. The README says nothing about chat.db or iCloud sync. The project is tiny (3 stars, 8 commits). No price is stated, so it is presumably free/OSS. — [GitHub: jvsteiner/detach](https://github.com/jvsteiner/detach)
- **imessage-exporter / imessage_database** (ReagentX): free, open-source Rust library plus CLI. It exports to TXT or HTML and runs database diagnostics. It is described as performing "read-only operations." It runs on macOS, Linux and Windows. The README states support as of macOS 27.2 and iOS 27.2, so it is actively maintained. — [README](https://raw.githubusercontent.com/ReagentX/imessage-exporter/develop/README.md)
- imessage-exporter attachment modes: `-c clone|compatible|efficient|disabled`. TXT export saves no attachments. `-r` points at a separate attachments root (for example, an external drive copy). The Homebrew build may lag behind releases. — [features.md / README mirror](https://github-redirect.dependabot.com/ReagentX/imessage-exporter/blob/develop/docs/features.md); [iDownloadBlog](https://www.idownloadblog.com/2023/02/22/imessage-export-terminal-tool/); [GitHub releases](https://github.com/ReagentX/imessage-exporter/releases); docs.rs lists crate v2.6.1 at time of search — [docs.rs](https://docs.rs/crate/imessage-exporter/latest)
- **iMazing** (DigiDNA; Mac and Windows; paid): exports iPhone messages per chat or for selected messages to PDF, Excel/CSV, TXT or RSMF, and can export attachments only. It works from the iPhone or iPhone backups, not from Mac chat.db. iMazing frames this as "save on computer, then delete on phone." Its caveat: with iCloud Messages on, iOS may offload older attachments to iCloud, making them unavailable to iMazing. — [iMazing messages feature page](https://imazing.com/transfer-iphone-text-messages-to-computer); [iMazing export guide](https://imazing.com/guides/how-to-export-iphone-text-messages-sms-and-imessages-to-your-computer-as-pdf-excel-csv-or-rsmf)
- iMazing pricing: one third-party site lists "$369.50/seat/year," which looks like a business/enterprise tier and could not be corroborated. MacRumors has a thread complaining about iMazing's license policy. — [Techjury](https://techjury.net/product-analysis/imazing/); [MacRumors thread](https://forums.macrumors.com/threads/unacceptable-imazing-license-policy.2477208/)

**General Mac cleaners and their Messages claims**
- **CleanMyMac (MacPaw)**: MacPaw's iMessage-cache guide tells users to run the general Cleanup scan to remove cache files. It also points to manual deletion in ~/Library/Messages/Attachments, warning this doesn't remove iCloud copies. CleanMyMac's dedicated attachments module covers Mail attachments, and I found no official page describing a Messages-attachments module. — [MacPaw: clear iMessage cache](https://macpaw.com/how-to/clear-imessage-cache-mac); [MacPaw: delete all messages](https://macpaw.com/how-to/delete-all-messages-mac); [CleanMyMac Mail attachments KB](https://macpaw.com/support/cleanmymac/knowledgebase/mail-attachments); [CleanMyMac blog: Messages taking up space](https://cleanmymac.com/blog/messages-taking-up-space-mac)
- **CleanMyMac "Cloud Cleanup"**: connects to iCloud (also Dropbox, Google Drive, OneDrive), scans, and lets you review and delete files. MacPaw's page doesn't say whether it sees Photos, Messages or backups, which implies iCloud Drive files only. The page mentions a 7-day free trial and no price. CleanMyMac is also sold via Setapp. — [MacPaw: manage iCloud storage on Mac](https://macpaw.com/how-to/manage-icloud-storage-on-mac)
- **MacKeeper**: its blog says its "Safe Cleanup" scans leftover Messages attachments (vendor claim). — [MacKeeper blog](https://mackeeper.com/blog/messages-taking-up-space-on-mac)
- **DeepClean** (deepclean.app): Mac disk cleaner with a free scan and no listed price. Its blog recommends Apple's Storage pane or in-Messages deletion and warns against deleting from the Attachments folder in Finder. — [DeepClean blog](https://deepclean.app/blog/messages-taking-up-space-mac)
- Other cleaner vendors with "clear Messages storage" SEO guides: Mole (mole.fit / mole.tw93.fun), Sweep for Mac, MacCleaner.io, DevCruft. I found no evidence in these sources of Messages-aware deletion features beyond guides. — [Mole](https://mole.fit/blog/how-to-clear-messages-storage-mac); [Sweep](https://www.sweepformac.com/guides/clear-imessage-cache-mac/); [MacCleaner.io](https://maccleaner.io/blog/messages-storage-mac.html); [DevCruft](https://devcruft.com/blog/messages-imessage-attachments-storage/)
- **Mister Plimsoll**: Glenn Fleishman's own disk-space app, mentioned in his Nov 2026 Six Colors column. It is a general disk analyzer, not a Messages tool. — [Six Colors, 2026-11-30](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)

**Apple built-ins**
- **iOS**: Settings > General > iPhone Storage > Messages, with "Review Large Attachments" and per-category lists (swipe-left to delete). — [Gadget Hacks](https://ios.gadgethacks.com/how-to/if-messages-consumes-too-much-iphone-icloud-storage-dont-delete-your-conversations-just-yet-0384614/); [Apple Community 256145787](https://discussions-jp-prz.apple.com/thread/256145787)
- **Apple's official free-up-iCloud steps for Messages (iOS 26+)**: in a conversation, tap the name > Photos > Edit > Select Photos > Delete > "Delete Attachment." On Mac: conversation Info > Photos, Cmd-select, right-click > Delete > "Delete Attachment." You can also delete whole conversations. The page says texts and attachments use iCloud storage under Messages in iCloud. — [Apple Support 108922](https://support.apple.com/108922)
- **macOS**: System Settings > General > Storage > Messages (i) lists attachments sorted by size and allows deletion. — [DeepClean](https://deepclean.app/blog/messages-taking-up-space-mac); [Detach search summary / maccleaner](https://maccleaner.io/blog/messages-storage-mac.html)
- **Six Colors (Nov 2026)**: the Mac Storage view is "undifferentiated and barely previewed." Deletion there is permanent ("You can't undo this action"). One example prompt deleted 59 items for 3.22 GB. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)
- **Messages > Settings > General > Keep messages** (30 days / 1 year / Forever): deletes whole old conversations and their attachments, not attachments only. — [DeepClean](https://deepclean.app/blog/messages-taking-up-space-mac). Fleishman believes the 30-day option appears only with iCloud Messages on and then applies to all devices. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)
- **"Download Attachments" setting** (iPhone/iPad/Mac): choose 30 days or Download All. There is no option to purge all downloaded attachments. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)

**iCloud storage overview tools**
- Apple's own breakdown: System Settings > [name] > iCloud > Manage shows usage per app and feature. You can delete old device backups (Mac: Manage > Backups > remove). Backups persist 180 days after iCloud Backup stops. Backups in use for a restore can't be deleted. — [Apple Support 108922](https://support.apple.com/108922); [Apple Mac Help mh36833](https://support.apple.com/guide/mac-help/mh36833)
- Contact photos and posters count toward iCloud storage starting in iOS/iPadOS/visionOS/macOS 26. — [Apple Support 108922](https://support.apple.com/108922)
- iCloud Photos: Recently Deleted is kept 30 days and doesn't count toward storage. If you're over quota, deleted items are removed immediately. Without iCloud Photos, the library is part of iCloud Backup. — [Apple Support 108922](https://support.apple.com/108922)
- Setapp's guidance estimates each iPhone backup at 3–5 GB and says you rarely need more than the latest one. App backups such as WhatsApp also live in iCloud. — [Setapp](https://setapp.com/how-to/how-to-manage-icloud-storage-on-mac)

### Inferences
- The market gap is real. No established, polished product does "Messages attachment review → delete correctly so it syncs." Detach is a hobby project that deletes files rather than messages. The major cleaners publish guides and route users to Apple's UI.
- iMazing is the main paid competitor for "archive attachments before deleting," but it is iPhone-centric and has an iCloud-offload blind spot.
- CleanMyMac Cloud Cleanup likely covers only iCloud Drive, not Messages, Photos or backups (inferred because MacPaw doesn't claim more).

### Gaps
- Current prices weren't verified from first-party pages for iMazing, CleanMyMac, DaisyDisk, MacKeeper or DeepClean. My unverified prior knowledge: iMazing sells a personal license around $40–60 one-time or by subscription, CleanMyMac costs about $40/yr, DaisyDisk is about $10 one-time, and OmniDiskSweeper is free. Re-check all of these.
- DaisyDisk and OmniDiskSweeper weren't researched in this session. Prior knowledge (unverified): both show ~/Library/Messages folder sizes when granted Full Disk Access and delete raw files only, with no Messages awareness.
- I found no specific "Chatlog" exporter product page. Other exporters (for example, iMessage-to-PDF tools) were not surveyed.
- No Reddit threads came up. Searches returned Apple Community and MacRumors threads instead.

## Q2: What can each tool see and do (analyze only vs delete)?

### Takeaway
Apple's built-ins (iOS iPhone Storage > Messages, Mac Storage > Messages, in-conversation Info > Photos) are the only tools that delete attachments through Messages itself, so the deletion is recorded in the database and synced. Third-party tools either read only (imessage-exporter, iMazing export, disk analyzers) or delete raw files from the Attachments folder (Detach, Finder-based cleaners), which does not remove the iCloud copy.

### Cited Findings
- imessage-exporter is read-only. It reads chat.db plus the Attachments directory and exports or diagnoses. — [README](https://raw.githubusercontent.com/ReagentX/imessage-exporter/develop/README.md)
- Detach deletes raw files (moves them to Trash) from ~/Library/Messages/Attachments. It doesn't say whether it touches chat.db or how it handles attachments that messages still reference. — [GitHub: detach](https://github.com/jvsteiner/detach)
- iMazing exports messages and attachments from the device or a backup. Deletion happens on the phone, by the user. — [iMazing](https://imazing.com/transfer-iphone-text-messages-to-computer)
- CleanMyMac's Messages guidance is either a general cache cleanup or manual Finder deletion, and MacPaw notes that deleting this way doesn't remove iCloud copies. — [MacPaw](https://macpaw.com/how-to/delete-all-messages-mac)
- The iOS "Review Large Attachments" view reportedly shows only attachments stored on the device, so cloud-only (offloaded) attachments can be missed. — [Apple Community 253877854](https://discussions.apple.com/thread/253877854); [Apple Community 254911318](https://discussions-jp-prz.apple.com/thread/254911318)
- Some users reported the Review option was missing, or the iCloud Messages view was blank. — [Apple Community 254447929](https://discussions.apple.com/thread/254447929)
- The Mac Storage > Messages view is a mixed, poorly previewed list of attachments, and deletion is permanent. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)

### Inferences
- A Mac app can analyze fully (read chat.db and join attachment rows to sizes, chats, dates and handles). To delete correctly, it should hand off to Messages' own UI rather than delete files. That handoff could open the conversation for the user, or deep-link to System Settings > Storage. No public API deletes a Messages attachment in a synced way.
- Analysis on the Mac is limited to locally downloaded attachments plus the metadata in chat.db. Offloaded or cloud-only attachments may appear as rows without files. Total iCloud Messages size (for example, 46 GB) is visible only in Apple's iCloud settings.

### Gaps
- I found no source documenting the AppleScript dictionary for Messages on macOS 26/27. Prior knowledge (unverified): the dictionary supports sending messages and file transfers and reading chats and participants, but has no delete-message or delete-attachment command. Shortcuts has a "Send Message" action but no delete action.
- I couldn't verify whether Detach checks chat.db references or attempts any DB update.

## Q3: How does deleting Messages attachments propagate across devices and iCloud?

### Takeaway
With Messages in iCloud on, deleting an attachment through Messages (in a conversation, or in the iOS/Mac Storage pane) removes it from iCloud and all devices, permanently. Deleting files from ~/Library/Messages/Attachments in Finder (or with a cleaner) removes only the local copy and leaves the iCloud copy. It can also leave broken placeholders in chat.db, and the attachment may re-download. Real-world sync is inconsistent, and users report iCloud usage not dropping.

### Cited Findings
- With iCloud Messages on, deleting an attachment on a Mac removes it everywhere. With iCloud Messages off on that Mac, deletion affects only that Mac. — [Six Colors, Nov 30 2026](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)
- On iPhone, removed attachments can be re-downloaded from iCloud. This refers to device-side offload, as opposed to deletion. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)
- Fleishman recommends testing first: save a copy via Show in Finder, delete, then check other devices. The author says there's "currently nothing to do" on the Mac about the cache. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)
- With Messages in iCloud, deleting on the Mac also removes the item from iPhone and iPad. Turning off Messages in iCloud stops syncing but frees no space by itself. — [DeepClean](https://deepclean.app/blog/messages-taking-up-space-mac)
- Deleting from Settings > iPhone Storage > Messages also removes items from iCloud when Messages syncs with iCloud. — [Gadget Hacks](https://ios.gadgethacks.com/how-to/if-messages-consumes-too-much-iphone-icloud-storage-dont-delete-your-conversations-just-yet-0384614/)
- Removing ~/Library/Messages/Attachments and Caches by hand "won't delete the message or attachment from iCloud; it just deletes the local attachment(s)." — [Apple Community 256000543](https://discussions.apple.com/thread/256000543)
- MacPaw also says Finder deletion doesn't remove iCloud copies. — [MacPaw](https://macpaw.com/how-to/delete-all-messages-mac)
- chat.db references each attachment by file path. Deleting files in Finder can leave broken placeholders and make the database misbehave, sometimes until the user signs out and back in. Deleting through Messages or Storage removes the DB entry and file together. — [DeepClean](https://deepclean.app/blog/messages-taking-up-space-mac)
- Don't hand-delete chat.db or the Attachments folder, because that can damage history. — [Mole](https://mole.tw93.fun/blog/how-to-clear-messages-storage-mac)
- Counter-reports: deleted attachments "show as deleted on my phone, but they are not deleting from iCloud." — [Apple Community 255749947](https://discussions.apple.com/thread/255749947). A user on iOS 16 said deletions are not immediate. — [Apple Community](https://discussions-cn-prz.apple.com/thread/252235233)
- Apple's official page describes deleting attachments to free iCloud space, but it doesn't explicitly state cross-device deletion semantics for Messages. In contrast, it does state them for iCloud Photos ("deleting on one device deletes on all"). — [Apple Support 108922](https://support.apple.com/108922)
- Messages in iCloud is end-to-end encrypted, with keys handled differently unless Advanced Data Protection is on, per Fleishman's commentary. — [Six Colors](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)

### Inferences
- A third-party app must never delete from ~/Library/Messages/Attachments or write to chat.db. That doesn't free iCloud space, risks DB inconsistency, and the files may re-download. Only Messages.app (via CloudKit sync) can propagate deletions. Conversely, a local cache purge would free Mac disk space (not iCloud), and even that is risky.
- Apple doesn't document the CloudKit sync and caching behavior, so any product messaging should include a "test with one attachment" step and expect lag in iCloud quota updates.

### Gaps
- I found no Apple-authored statement explicitly saying that "deleting attachments in Storage > Messages syncs deletions to iCloud." The evidence is third-party and anecdotal, though consistent.
- No technical write-up was found on how deletions are recorded (for example, chat.db sync tables or CloudKit tombstones).

## Q4: What are the technical constraints (chat.db access, sandbox, Full Disk Access, URL schemes, scripting)?

### Takeaway
Reading chat.db requires Full Disk Access (TCC), granted to the process that opens the file. This in practice means Developer ID distribution outside the Mac App Store, because sandboxed apps can't reach ~/Library/Messages, and Apple documents no entitlement for it. No documented URL scheme opens a specific existing conversation. On iOS 26 even `sms:`/`imessage://`/`messages://` open the compose sheet.

### Cited Findings
- chat.db is at ~/Library/Messages/chat.db and protected by TCC. Without Full Disk Access, opening it returns a permission error. FDA must be granted to the process that opens it (for example, the IDE, not Terminal, when run from an IDE terminal). — [macos-messages docs: permissions](https://macos-messages.readthedocs.io/en/latest/permissions/)
- Any app with FDA (for example, a terminal) can read chat.db, and security tooling exists to protect it. — [North Pole Security cookbook](https://northpole.security/cookbook/protect-imessage-database.md)
- Apple Developer Forums thread "A way to access ~/Library/Messages for a sandboxed app?" exists, but no answer was retrievable. A forum reply suggests a sandboxed app has limited access even with FDA and may need NSOpenPanel (unverified). — [Apple Dev Forums 29516](https://developer.apple.com/forums/thread/29516); [Apple Community 255569972](https://discussions.apple.com/thread/255569972); [Apple Dev Forums 748291](https://developer.apple.com/forums/thread/748291)
- Detach (Developer ID signed, not on the Mac App Store) requires FDA. — [GitHub: detach](https://github.com/jvsteiner/detach)
- ChatGPT's Apple Messages plugin (Aug 2026) required AppleScript automation, Accessibility, and Full Disk Access approvals, drawing privacy scrutiny. — [Fortune, 2026-08-26](https://fortune.com/2026/08/26/chatgpt-apple-messages-plugin-privacy-security/)
- Schema references for chat.db include message, attachment and the message_attachment_join tables. — [Jachimo chat.db reference](https://jachimo.github.io/research/imessage-chatdb-reference); [Simon Willison](https://www.simonwillison.net/2020/May/22/using-sql-look-through-all-your-imessage-text-messages); [Atomic Object](https://spin.atomicobject.com/search-imessage-sql/)
- The documented `sms:<phone>` scheme launches Messages, and Apple's archived docs say no body is allowed (Sendblue shows a body parameter working, which conflicts). On iOS 26, `sms:`, `sms://`, `imessage://`, `messages://` and `imessage://open` open the compose view rather than the main list. Suggested workaround: a Shortcut triggered via `shortcuts://run-shortcut?name=`. No documented way exists to jump to an existing thread. — [Apple archived SMS links](https://developer.apple.com/library/ios/featuredarticles/iPhoneURLScheme_Reference/SMSLinks/SMSLinks.html); [Apple Community 256213344](https://discussions-jp-prz.apple.com/thread/256213344); [Apple Dev Forums 805639](https://developer.apple.com/forums/thread/805639); [Sendblue](https://docs.sendblue.com/guides/imessage-link-button/)
- An iMessage export via imessage-exporter can use a chat.db and attachments copy on an external drive (the `-r` flag), so analysis can run on a copy. — [README mirror](https://github-redirect.dependabot.com/ReagentX/imessage-exporter/blob/develop/docs/features.md)

### Inferences
- Product implication: ship via Developer ID and notarization with FDA onboarding, or use a non-sandboxed helper. A Mac App Store build likely can't do chat.db analysis. It could at most analyze a user-selected copy via NSOpenPanel, which is unverified.
- Opening the right conversation for the user to delete from could work with `sms:<handle>` / `imessage:<handle>` on macOS. The handle comes from chat.db `handle.id`. This likely opens or creates the 1:1 thread. Group chats have no documented deep link.
- Reading chat.db while Messages is running should use read-only SQLite (WAL-aware) on a copy, to avoid corruption.

### Gaps
- No authoritative Apple doc was found on whether MAS-sandboxed apps can ever obtain chat.db access (temporary-exception entitlements, etc.).
- AppleScript and Shortcuts deletion capability is unconfirmed in sources. I believe there is none (see Q2 gaps).
- No macOS 27-specific changes to URL schemes or to the Messages TCC protection were found.

## Q5: Does any competitor dedupe iMessage attachments against the Photos library?

### Takeaway
I found none. Apple's Photos Duplicates album only scans inside the Photos library and explicitly misses iMessage attachments. No cleaner or exporter advertises cross-checking Messages attachments against Photos. That makes it a white-space feature.

### Cited Findings
- The Photos Duplicates album "will not find images stored outside that library" and names iMessage attachments as an example. Photos shared over iMessage land in ~/Library/Messages/Attachments and often also in Downloads. A checksum approach is suggested for exact copies outside Photos. — [Theodore HQ](https://www.theodorehq.com/muse/blog/posts/find-duplicate-images-mac)
- The Duplicates album catches exact or near-exact matches but misses bursts and edits. It appears only after a background scan, which can take days. — [Theodore HQ](https://www.theodorehq.com/muse/blog/posts/find-duplicate-images-mac); [dblabsapps](https://dblabsapps.com/how-to/find-remove-duplicate-photos-iphone/)
- Search across duplicate-cleaner vendors (Crumb, PhotoCleaner, DiskMop, Theodore) found no Messages ↔ Photos dedupe claims. — [Crumb](https://cleanwithcrumb.com/blog/how-to-delete-duplicate-photos-on-mac/); [PhotoCleaner](https://usephotocleaner.com/blog/delete-duplicate-photos-iphone/); [DiskMop](https://diskmop.com/blog/find-duplicate-similar-photos-iphone)
- TidBITS Talk discusses a related pain point: getting unsaved shared photos out of the library. — [TidBITS Talk](https://talk.tidbits.com/t/how-do-i-get-unsaved-shared-photos-out-of-my-photos-library/21112)

### Inferences
- The feature is feasible on Mac. Hash the local Messages attachments, then compare them to Photos originals or derivatives via PhotoKit, or via osxphotos-style library reads with fingerprints. Byte hashes will often fail because Messages may transcode or compress images and Photos may store HEIC originals, so perceptual hashing or EXIF and capture-date matching is likely needed.
- Value proposition: "This 1.2 GB of Messages attachments is already safe in your Photos library — delete from Messages." That safety message also addresses the "save before you delete" advice that every guide repeats.

### Gaps
- osxphotos capabilities and fingerprint fields weren't researched in this session.
- I can't rule out niche apps, and no exhaustive App Store search was done.

## Q6: What user complaints and unmet needs exist?

### Takeaway
There are many complaints about Messages in iCloud ballooning, from tens of GB to a reported 700+ GB. Users report iCloud and device sizes not matching, deletions not freeing iCloud space, no bulk purge of downloaded attachments, poor Mac review UI, and fear of losing conversations. Apple hasn't improved the experience, per a Nov 2026 Six Colors column.

### Cited Findings
- Jason Snell's case: 46.2 GB of Messages in iCloud with 3,261,301 messages, against 4.8 GB on iPhone and 5.91 GB on Mac. Fleishman says Apple "did not engineer Messages in iCloud well and has not improved it." He also says caching behavior is undocumented, and the Mac cache seems to evict only when the disk is low. — [Six Colors, 2026-11-30](https://sixcolors.com/post/2026/11/the-unbearable-heaviness-of-messages-in-icloud/)
- "Over 700GB of Messages in iCloud" thread. A user reports a single account jumping to more than 750 GB. — [Apple Community 256126593](https://discussions-jp-prz.apple.com/thread/256126593)
- Messages takes 2.17 GB locally versus 12.3 GB in iCloud. — [Apple Community 256170447](https://discussions-kr-prz.apple.com/thread/256170447)
- "Messages taking up way too much space in iCloud." — [Apple Community 256145787](https://discussions-jp-prz.apple.com/thread/256145787)
- "Message Attachments Taking Up Tons of Space on Mac Despite Messages Being in iCloud." — [Apple Community 256134107](https://discussions-cn-prz.apple.com/thread/256134107)
- About 30 GB of attachments downloaded locally on a Mac with iCloud Messages. — [Apple Community 254164207](https://discussions-cn-prz.apple.com/thread/254164207)
- "How do I find iMessage attachments to delete and reduce storage on iCloud?" — [Apple Community 256075967](https://discussions.apple.com/thread/256075967)
- "How do I archive messages and free up iCloud space without losing data?" — [Apple Community 256070107](https://discussions-jp-prz.apple.com/thread/256070107)
- Users want to delete attached photos in iCloud without deleting the messages. — [Apple Community 254911318](https://discussions-jp-prz.apple.com/thread/254911318)
- A "Top Conversations" storage discrepancy is reported. — [Apple Community 251545362](https://discussions-cn-prz.apple.com/thread/251545362)
- Text messages used all of a 5 GB free tier with attachments. — [Apple Community 254415598](https://discussions-cn-prz.apple.com/thread/254415598)
- MacRumors users ask how to free text-message storage without deleting threads, and how to turn off iCloud Messages without losing messages. — [MacRumors 2285834](https://forums.macrumors.com/threads/free-up-text-message-storage-space-without-deleting-threads.2285834); [MacRumors 2355069](https://forums.macrumors.com/threads/turning-off-icloud-messages-backup-without-deleting-messages.2355069/)
- A MacRumors user tried to limit Messages storage with a disk image. — [MacRumors 2375681](https://forums.macrumors.com/threads/limit-messages-storage-using-disk-image.2375681)
- Gadget Hacks advises "don't delete your conversations just yet," because attachments can be targeted instead. — [Gadget Hacks](https://ios.gadgethacks.com/how-to/if-messages-consumes-too-much-iphone-icloud-storage-dont-delete-your-conversations-just-yet-0384614/)

### Inferences
Unmet needs a Mac app could address:
1. An accurate per-conversation and per-type breakdown, including attachments not downloaded locally (from chat.db metadata).
2. "Already in Photos" or "already exported" safety marking.
3. Archive-then-delete workflows (export originals and transcripts first, imessage-exporter style).
4. Guided deletion through Messages so it actually syncs.
5. Explaining the iCloud vs local cache discrepancy.
6. Tracking whether iCloud usage actually drops after deletion.

### Gaps
- No Reddit threads surfaced in searches. Reddit sentiment (r/iphone, r/applehelp, r/macapps) is uncovered.
- None of the Apple Community threads cited has a confirmed Apple-staff resolution, and most have no accepted fix.
