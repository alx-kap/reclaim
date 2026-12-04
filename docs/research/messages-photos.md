# Messages and Photos: what's stored where, and how to clean up Messages

_Research for M2, 2026-12-04. Sources: Apple Support pages, community reports, and measurements on the author's Mac (macOS 27.2). Aggregates only._

## 1. How a photo ends up in both places

Messages and iCloud Photos are **separate stores**. Apple counts both against iCloud ("texts and attachments that you send and receive use your iCloud storage", [Apple](https://support.apple.com/en-us/108922)). Nothing is shared or de-duplicated between them.

| How it happened | In Photos? | In Messages? | iCloud cost |
|---|---|---|---|
| You take a photo with the Camera, then send it | Yes (the original) | Yes, its own copy (often byte-identical; sometimes re-encoded) | **Twice** |
| You send the same photo to 3 chats | Yes, once | 3 copies | **4×** |
| You take a photo with the camera *inside* Messages | Only if "Save Captures to Photo Library" is on ([iPhoneLife](https://www.iphonelife.com/content/save-messages-camera-photos)) | Yes | Once or twice |
| Someone sends you a photo, you do nothing | No (see "Shared with You" below) | Yes | Once (Messages) |
| Someone sends you a photo, you tap Save | Yes, a **real, separate copy** | Yes | **Twice** |
| You delete a photo from Photos after sending it | No | Yes, still | Once (Messages) |

**"Shared with You" isn't a copy in your library.** Apple says that with Shared with You on for Photos, a received image "also appears in your photo library" ([Apple](https://support.apple.com/guide/messages/change-shared-settings-messages-mac-icht3126e98b/mac)). On this Mac those items live in a *separate* local library, `~/Library/Photos/Libraries/Syndication.photoslibrary` (**124 GB on this Mac's disk**). They are not in your own library, not in iCloud Photos, and go away when deleted in Messages. Only tapping *Save* makes a real library item. Verified: all 5,647 Photos items Reclaim matched to Messages are real library items (`ZSYNDICATIONSTATE = 0` in a copy of Photos.sqlite). So "already in Photos" in Reclaim means a real, separate copy that survives deleting the Messages one.

## 2. The author's numbers (photos and videos only)

| | Total | Not on this Mac (can't check) | Also in Photos | Only in Messages |
|---|---|---|---|---|
| **Sent by you** | 76.5 GB (8,120) | 8.9 GB (177) | **48.2 GB** (3,812): videos 38.1 GB (441), photos 10.1 GB (3,371) | 19.4 GB (4,131): videos 14.7 GB (314) |
| **Received** | 68.6 GB (18,572) | 1.4 GB (303) | **14.7 GB** (2,871): videos 9.2 GB (677), photos 5.4 GB (2,194) | 52.6 GB (15,398): videos 22.8 GB (1,826) |

- **62.8 GB is stored twice** (in Messages and in Photos). **47.3 GB of it is 1,118 videos**: the big lever, few clicks. Photos are 15.5 GB spread over 5,565 items.
- Sent photos mostly match because they *are* your camera originals (Photos item dated before or within an hour of the message). Received matches are photos you saved.
- 757 Photos items were sent to more than one chat (1,036 extra copies in Messages).
- 92.7 GB of your Photos library (5,647 items) also exists somewhere in Messages.
- "Only in Messages" (72 GB) has no other copy. Deleting it loses it, unless it's saved first.

## 3. Ways to delete Messages attachments

| Way | Scope | Bulk? | Identity of items | Notes |
|---|---|---|---|---|
| Messages → conversation → Details → Photos → select → Delete | One conversation | Yes (Shift/⌘-click; Apple's two pages disagree on the key) | None in accessibility data (grid cells are bare images) | Official ([Apple](https://support.apple.com/guide/messages/icht1035/mac)) |
| **System Settings → General → Storage → Messages ⓘ** | **All conversations** | Yes (table, Delete…) | **Rows show file name, last-accessed date and size; "Show in Finder" reveals the exact file** | Sorted by size. Community reports say it sometimes omits items ([Apple Community](https://discussions.apple.com/thread/255184485)) |
| iPhone Settings → General → iPhone Storage → Messages → Photos / Videos / Review Large Attachments | All conversations, by type | Yes (Edit → select) | Thumbnails only | On the phone, not reachable from Reclaim |
| Messages → Settings → Keep messages (30 days / 1 year) | Everything older | Automatic | — | **Deletes texts too.** Ruled out for the author |
| AppleScript / Shortcuts / an API | — | — | — | **None exists** for deleting attachments |
| Editing chat.db or the Attachments folder | — | — | — | Unsafe; doesn't free iCloud; can corrupt Messages. Forbidden (CLAUDE.md) |

After deleting: items stay in Messages' **Recently Deleted for up to 30 days** and are removed from iCloud after 40 days, unless removed from Recently Deleted (View → Recently Deleted) ([Apple](https://support.apple.com/guide/messages/icht1035/mac)). Apple doesn't say whether Messages' Recently Deleted counts against iCloud; community reports say space comes back only after emptying it.

## 4. What this means for Reclaim

- **Videos first.** 47 GB in 1,118 items is worth a guided flow; 15 GB in 5,565 photos is a second, optional pass.
- **One bulk step instead of 350 conversations.** The Storage list in System Settings covers every conversation, is sorted by size, and shows name/size/date for each row. Reclaim can identify those rows (exact file name + size + date), select them in the table through Accessibility (`AXSelectedRows` on a standard table), and leave the final **Delete…** to the user. One confirmation for gigabytes, with nothing deleted that the user didn't see selected.
- **Finish properly.** Prompt to empty Recently Deleted (or explain the 30/40 days), then check Apple's figure.
- **Still to verify on this Mac before building:**
  1. Does the Storage list hold every attachment (compare its row count with chat.db)?
  2. Does Reclaim's Accessibility access let it read the cell text and set the selection?
  3. Is "Delete…" there the same as deleting in Messages (syncs to iCloud, goes to Recently Deleted)? Test with one item the author picks.

## 5. Results of the checks (2026-12-04)

1. **The Settings list shows only the 400 largest attachments** (37.2 GB of 126 GB here). It's a cutoff, not random gaps.
2. **Rows are readable and the selection can be set** through Accessibility: 400 rows in ~5 s; 237 map to exactly one file by name + size, 116 to several (the same video in several chats), 47 show a different name. 92 rows are byte-identical copies of items in Photos.
3. **Not run.** Driving System Settings proved too fragile: the window can open on another pane, the list only appears after Storage finishes calculating, and finding elements in its large accessibility tree was slow enough to hang twice. The author judged the automation too fragile (2026-12-04). Nothing was selected or deleted.

**Conclusion:** no robust way exists for an app to delete, or reliably select, Messages attachments on macOS. Reclaim should identify and explain, and leave deletion as a clear manual step in Apple's own UI.

**Built instead (2026-12-04):** Clean Up Messages shows a list that mirrors the Settings list (same order, names and sizes) and marks each row Safe or Keep; the user deletes there. The Settings list's "Last Accessed" column can't be mirrored: reading files to compare them updates their access date.

**First real use (2026-12-04, author):** 47 attachments (18.37 GB) deleted from System Settings' Messages list. On this Mac their chat.db rows and files are gone; Reclaim's list dropped them and "freed" went up. **They don't appear in Messages → Recently Deleted on the Mac or the iPhone.** Open: did the deletion sync to iCloud/iPhone (checking one known video on the iPhone)?

**Follow-up (2026-12-04):** on the iPhone the thread still shows the video's name and offers a download from iCloud. On the Mac, the 47 attachment rows are gone from chat.db, their files are gone, and **49 attachments from the previous scan are listed in `sync_deleted_attachments` (guid, recordID)**, Messages' queue of deletions for CloudKit. So the Settings list does record real deletions for iCloud (bypassing Recently Deleted); whether and when iCloud and the iPhone apply them is open. Test: does the download on the iPhone actually succeed? Until settled, Reclaim must not count "row gone on this Mac" as iCloud space freed.

**Settled (2026-12-04): System Settings' Messages list deletes only this Mac's copy.** On the iPhone, the deleted IMG_2450.mov still downloads from iCloud and plays. The Mac's chat.db drops the rows and files (and lists them in `sync_deleted_attachments`), but iCloud keeps them. Consequences: (1) that route frees Mac disk, not iCloud; never send users there for iCloud space. (2) After it, the Mac's chat.db no longer knows those attachments, so a Mac app can't see what iCloud still holds. This likely explains part of the 148 GB measured vs 217 GB Apple gap. (3) The 47 videos (18.37 GB) are still in iCloud; deleting them now has to happen on the iPhone.

**Revised after more research (2026-12-04):** Michael Tsai (2024, citing Ryan Jones) reports that deleting attachments from the Storage lists in System Settings "actually deletes them from the cloud and all devices" ([mjtsai.com](https://mjtsai.com/blog/2024/07/03/deleting-messages-attachments-everywhere/)); this Mac queuing them in `sync_deleted_attachments` fits. Others report deletions applying inconsistently across devices and the iCloud figure not moving for weeks. The iPhone download may have come from the "Sent via iCloud" link or a device that hadn't caught up. So the Settings list stays the recommended route, described as permanent and everywhere, and Apple's figure is tracked over weeks to confirm. Apple's Messages figure stayed 217 GB right after the deletion; check again over the next weeks.
