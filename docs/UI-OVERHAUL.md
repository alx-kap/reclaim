# Reclaim — UI overhaul plan

_Drafted 2026-12-04. Replaces the "UI polish pass" follow-up in PLAN.md (M3)._

**Status:** Phase 0 in progress. Clickable mockups (private design canvas "Reclaim UI overhaul mockups") cover Welcome, Home, Make Videos Smaller, Messages Already in Photos, Photos and Messages storage, History and the Check iCloud sheet. The author approved the direction on 2026-12-04; then Phase 1.

**Phase 1 (2026-12-04, branch `ui-overhaul`):** `Sources/Reclaim/Design/`: `DesignSystem.swift` (spacing, type, colours with dark variants), `ByteFormat.short` (one rounding rule, tested), `HeroNumber`, `SectionHeader`, `StatusTag`, `StorageBar`, `MediaGrid`/`MediaTile`, `JobScreen` (native `.inspector` + ⌥⌘I), `PrimaryActionBar`, `DoneState`, `GroupedRows`/`JobRow`/`StepRow`, button helpers. Gallery: `--gallery`. Checked in the app (dark mode): Home parts, job grid with selection and inspector. Not yet tried: the shrink → ready → done flow in the gallery, light mode, VoiceOver. `Card`/`StatTile`/`SizeBarRow` stay until Phases 2–5 replace their users. 

**Phase 2 (2026-12-04):** sidebar Home / Free Up Space (Make Videos Smaller, Messages in Photos) / Your Storage (Photos, Messages); `HomeView` (iCloud bar from Apple's figures, falling back to the latest Messages reading; hero = video re-encode estimate + Messages videos already in Photos; permission rows only while one is missing; jobs ranked by size; "freed so far" = shrunk videos + Messages deleted since the starting point); `CheckICloudSheet` (also records a Messages reading when that figure changes); Settings window (iCloud figures and readings, default video quality — now remembered between launches, Export); menus: File → Export Audit… ⌘E, View → Check Again ⌘R / Check iCloud… ⇧⌘I, Go → ⌘1–⌘5. Overview removed (its lever list, unshipped levers and "how this is estimated" are gone from the UI; the export still has them). Sidebar footer shows scans only while they run. Checked in the app: Home, sheet, Settings, Go menu. Found: Full Disk Access is currently **off** for Reclaim on the author's Mac (Messages figures come from the cache); Home now says so.

**Phase 3 (2026-12-04):** Make Videos Smaller rebuilt on `JobScreen`: hero = possible saving of the listed videos (or "saved so far" when none are left), quality picker + "Test albums only" tag, thumbnail grid (only startable videos are selectable; status shows on the tile: working, Ready, Saved), Made Smaller and Not Included sections, filter and sort in the toolbar, inspector (⌥⌘I) with the restyled detail (per-video quality, 10-second preview, compare, undo, play, step list), one action bar (Shrink N · Pause · ready → Compare… / Remove N Originals… with one short confirmation · run summary), and a "Freed X" done state after a removal. Explanatory captions moved into tooltips. Removed: stat tiles, list rows, ready banner. Checked in the app on the shrunk test videos (grid, inspector, focus highlight). Flow run on 4 fresh test copies (`--import-test-set --count 4`, author's go-ahead 2026-12-04): 2 shrunk from the new screen → Ready on the tiles → Compare (full-length side by side) → Remove 2 Originals → Reclaim's confirmation → Apple's dialog (confirmed by the author) → "30 MB freed" done state; journal items 29–30 `done`, originals in Recently Deleted. Fixed on the way: **favorites and videos in the person's own albums were pre-checked** (old M3 auto-check; violated the safety rule) → `ReencodeCandidates.preselected` + test; header text squeezed letter-by-letter with the inspector open → `JobScreen` header wraps its controls under the title (`ViewThatFits`); tiles jumped while measured sizes came in → "Biggest Saving" sorts by the estimate; the bar now says "Removing originals · confirm in Photos' dialog" while Apple's dialog is up. Not run: Undo of a ready copy (needs another Apple dialog). Left in the library: 2 unshrunk test copies (a favorite and a favorite in "Reclaim Test B"), available for the next test.

**Phase 4 (2026-12-04):** Messages in Photos (was Clean Up Messages) rebuilt on `JobScreen`: hero = videos already in Photos, live "deleted since" counter on the right (context menu: start counting from now), three `StepRow`s (Open Settings · Show Me popover with the how-to and the "deletes everywhere, for good" warning · Add Reading… opens the Check iCloud sheet, with the drop since the first reading), "Largest in Messages" as rows mirroring System Settings (thumbnail, name and size as Settings shows them, conversation and date, In Photos / Keep tags; an In Photos row opens the Messages-vs-Photos compare), All / In Photos filter, the photos second pass as a disclosure, action bar with "N of 400 marked In Photos" + Open Storage Settings. Removed: step cards, the Check iCloud card with its chart (readings live in the sheet and Settings; a chart comes back in History). `StepRow` no longer merges its button into one accessibility element. Checked in the app (Full Disk Access is still off, so thumbnails show icons and data is from the cache).

**Phase 5 (2026-12-04):** Your Storage restyled. Photos: title + total ("430 GB in 19,342 items · 349 GB only in iCloud"), one storage bar (Videos / Live Photos / Photos / Other), By Type table (Shared Albums as a grey extra row, not counted) beside By Year chart (`YearChart`: biggest year highlighted, sparse early years folded into "Earlier" so labels stay readable), Largest Items as a `MediaGrid`; click → inspector with the item's details. Messages: total + "also in Photos", storage bar, collapsed Breakdown (by type, by year, Keep Messages), conversation table trimmed to Conversation / Size / Can Free / Also in Photos / Items / Years, inspector with the conversation detail (native `.inspector` works beside the table now). **History** (new, sidebar + Go ⌘6 + link on Home): "freed so far", videos made smaller per day (`ReplaceHistory.days`, tested; Recently Deleted end date), Messages deleted since the starting point with "Waiting for iCloud" until Apple's figure drops, iCloud readings (chart from two readings). Removed: `Card`, `StatTile`, `SizeBarRow`, `DetailColumn`, `InPhotosTile`, `SplitBar`. Checked in the app. Open question carried from the mockups: "freed so far" includes Messages deletions iCloud hasn't confirmed yet.

**Phase 6 (2026-12-04):** Welcome screen rebuilt from the mockup (icon, one line, Photos / Messages (Full Disk Access · read only) / Contacts (optional) rows that turn green with "Allowed", the Full Disk Access how-to shown after Open Settings is clicked, one privacy line, Continue). Shared `LoadingState`; Messages in Photos now asks for Full Disk Access with an Open Settings button instead of a dead end. `MediaGrid` keyboard: ←→↑↓ move the highlight, Space ticks it (or previews when nothing is selectable). Contrast: new `DS.Color.warning` for orange text (dark-mode orange text was ~3.5:1); the destructive orange stays for button fills. Dev flags: `--welcome` (show the welcome screen again) and `--light` / `--dark`. Checked in the app: welcome (light), Home and Make Videos Smaller (light). **Not verified:** grid keyboard handling (background tools can't send keys to the grid) and a full VoiceOver run. Next: Phase 7, the mom test.

**Phase 7 (started 2026-12-05, branch `ui-phase7` from `main`):** dry run of the 3 tasks by Claude, then the real test by the author with someone new to the app; script and observation sheet in `docs/MOM-TEST.md`. Fixed from the dry run: Home shows free iCloud space read from Apple (`ICloudQuota`, `brctl quota`; 2 tests) so "How full is iCloud?" has an answer without typing; used + free sizes the bar when no plan is picked; Make Videos Smaller says "No videos to shrink" instead of an empty page when everything is Not Included; `--welcome` no longer traps Continue. Waiting on: the real session (setup in MOM-TEST.md: Full Disk Access back on, 4 test copies, decide whether task 3 deletes).

## 1. Goal
Clean, modern and native. **Simple enough for a 70-year-old** to free space without help. **Powerful enough** that the author can still see every number, filter, compare and export.

These two goals don't need two modes. Use one rule throughout: **the simple path is what you see first, and the power is one click deeper** (inspector, table columns, menus, keyboard). Don't add a "Simple / Advanced" switch.

## 2. Why it feels like "AI slop" today
Taken from the current screens (Overview, Photos, Shrink Videos, Messages, Clean Up Messages):

1. **The app is laid out like an engineering report, not around what the user wants to do.** The sidebar mixes data sources (Photos, Messages) with jobs (Shrink Videos, Clean Up Messages). The Overview is an audit with "Planned for M3" tags, "How this is estimated" links, and GB fields to fill in.
2. **Tile soup.** Every screen opens with a row of 4–5 identical stat tiles, then rounded cards that each carry a title and a gray subtitle. Nothing stands out, so no screen has a clear focal point.
3. **Gray explanatory text everywhere.** Subtitles under titles, hints next to controls, captions under rows, a footer that reads "Nothing is removed without your review." Some of it is small (`.caption`/`.caption2`) and low-contrast, so it's hard to read for older eyes. There are about 70 `.secondary` styles across the views.
4. **Too many decorative styles:** gradient bars, coloured capsule tags, `~` prefixes, a ✨ sparkles icon, and filenames such as `IMG_7364.MOV` where a picture would be clearer.
5. **No shared pattern.** Each job screen invented its own layout. Clean Up Messages has a hero number and three step cards. Shrink Videos has tiles, a segmented control, a list and a bottom bar. Neither looks like the other or like the analytics tabs.
6. **Jargon shows on the surface:** 1080p, HEVC-style quality names, "Safe/Keep" badges, "Unpicked burst frames", "Within 4% of Apple's figure".

## 3. Proposed information architecture

```
Sidebar
  Home                      ← start here; one number, a short list of jobs
  ── Free Up Space ──
  Make Videos Smaller       (Shrink Videos)
  Messages Already in Photos (Clean Up Messages)
  …later jobs appear here only once they ship (Live Photos, Screenshots, Similar Photos) — Similar Photos shipped in M4 and Clutter (screenshots, documents, blurry shots) in M5
  ── Your Storage ──
  Photos                    (today's Photos tab: breakdowns, largest items)
  Messages                  (today's Messages tab: conversations table)
  ── 
  History                   (what was shrunk/removed, saved so far, undo where possible)

Settings window (⌘,)        iCloud figures, default video quality, export, test-set info
```

- **Home** answers three questions in this order: how full is my iCloud (one bar), how much can I free (one big number), and what should I do (2–4 large rows, each with one button that opens a job). Unshipped levers are hidden: no "Planned for M6".
- **Jobs** ("Free Up Space") are what the mom-level user ever needs.
- **Your Storage** holds the analytics for the curious and the author. Same data as today, restyled.
- **History** gathers the scattered "Saved so far", "Shrunk" sections and results banners into one place.
- Typing in Apple's figures moves to a small **"Check iCloud" sheet**. Home prompts for it once ("Add your iCloud numbers"), and the Messages job prompts for it every few days. Settings shows the history.

## 4. Design language

**Native first.** Use macOS's own building blocks (sidebar `List`, `Table`, grouped `Form`, `.inspector`, toolbar, sheets, `confirmationDialog`, system materials) instead of custom cards. System Settings already looks like this to a 70-year-old Mac user, so it feels familiar.

| | Rule |
|---|---|
| Focal point | One hero element per screen (a number, a grid or a player). Everything else is visually quieter. |
| Type | Body text at `.body` or larger. `.caption` only for table metadata, never for something you have to read. One title per screen (`.largeTitle`), section headers in `.headline`. |
| Colour | System accent for actions. Green means only "space freed", orange/red only "will delete". No gradients. |
| Pictures over filenames | Every list of media shows thumbnails, with the date as the label. Filenames go in the inspector. |
| Buttons | One prominent primary button per screen, bottom-right, with a verb and a number: "Shrink 12 Videos". Secondary actions go in the toolbar or menus. |
| Copy | Labels, not sentences. No subtitle under titles, no hint next to controls. Explanations live in a "?" popover or in the confirmation dialog, where they matter. Plain words: "smaller", "already in Photos", "free". |
| Numbers | One rounding rule (e.g. "184 GB", "1.8 GB", "620 MB"). No `~`. Use "about" once in the hero sentence only when it's an estimate. |
| Motion | Only to explain: the hero number counts as space is freed, rows animate out when they're done, and progress shows on the item itself. |
| Density | Generous spacing on Home and job screens. Tables in Your Storage can stay dense (power view). |

## 5. One pattern for every job
Every "Free Up Space" screen uses the same `JobScreen` scaffold, so learning one teaches all of them:

1. **Header:** the title and one sentence with the number: "Free about 184 GB by making 1,406 videos smaller."
2. **Review:** a thumbnail grid of the items. Safe items come pre-selected; the safety rules still decide what is never pre-checked. Grouping and sorting sit in the toolbar. Space opens Quick Look-style preview, and the inspector (⌘⌥I) shows technical details.
3. **Do it:** one primary button at the bottom-right. Then a progress state on the same screen, with pause/resume.
4. **Confirm:** the real explanation sits in the dialog right before anything destructive, followed by Apple's own dialog (unchanged safety flow).
5. **Done:** a "Freed X GB" state with the hero number, and a link to History.

The Messages job keeps its "steps" because the user has to act in System Settings or Messages. Those steps become a short numbered checklist inside the same scaffold, not three cards with paragraphs. The scaffold has to work for both deletion routes still under test (System Settings list vs inside Messages).

## 6. Power features (one click deeper)
- **Inspector** on every job and storage screen: resolution, codec, bitrate, quality preset, match method, file paths, journal state.
- **Tables** in Your Storage with sortable, hideable columns (today's conversation table, kept and cleaned up).
- **Keyboard:** ⌘1–⌘5 for sidebar items, Space for preview, ⌘A select all, ⌘F search/filter, ⌘R rescan, ⌘E export, ⌘, Settings.
- **Menus:** a real menu bar (File → Export Audit…, View → Show Inspector / Sort / Filter, Window), so features aren't hidden behind toolbar icons.
- **Settings:** default video quality, iCloud figures and their history, test-set guard status (dev builds), reset.
- Compare/Preview sheets (videos side by side, Messages vs Photos match) stay. They get the new styling and a consistent toolbar.

## 7. Phases

| # | Phase | Delivers | Done when |
|---|---|---|---|
| 0 | **Mockups & sign-off** | Clickable HTML mockups of Home, one job screen (Make Videos Smaller), Photos storage view, Check iCloud sheet | Author approves IA (§3), the look (§4) and the job pattern (§5) |
| 1 | **Foundations** | `DesignSystem.swift` (spacing, type, colours, number formatting), components: `HeroNumber`, `StorageBar`, `MediaGrid` (thumbnails, selection, Quick Look), `JobScreen` scaffold, `PrimaryActionBar`, `DoneState`. Delete `Card`/`StatTile`/`SizeBarRow` once unused. Copy guide (short) in this doc | Components previewed in Xcode previews / a spike screen |
| 2 | **Navigation & Home** | New sidebar, Home, Settings window, Check iCloud sheet, menus and shortcuts | Home shows real numbers; old Overview removed |
| 3 | **Make Videos Smaller** | Shrink Videos rebuilt on `JobScreen` (largest, most complex screen, so it proves the pattern) | Same capabilities as today (presets, per-video quality, preview, compare, pause/resume, review → remove, undo) checked in the app on test copies |
| 4 | **Messages Already in Photos** | Clean Up Messages on `JobScreen` with thumbnails instead of filenames | Checked in the app; nothing writes to Messages (read-only rule unchanged) |
| 5 | **Your Storage & History** | Photos and Messages views restyled (charts, tables, inspector); History screen from the journal and savings files | All of today's numbers are still reachable |
| 6 | **Onboarding, states, accessibility** | Onboarding (3 screens, one permission each), empty/loading/error/permission states, VoiceOver labels, contrast check, keyboard pass | VoiceOver can complete one job end-to-end |
| 7 | **The mom test** | 3 tasks without help: "How full is iCloud?", "Make your videos smaller", "Remove Messages videos you already have in Photos". Watch, note where she hesitates, fix | She completes all 3 without asking |

Phases 3 and 4 are independent once 1–2 are done.

## 8. Out of scope / unchanged
- Safety flow: our confirmation followed by Apple's, the journal, `TestSetGuard`, Messages read-only. Visuals change, guarantees don't.
- ReclaimCore logic. The overhaul is limited to `Sources/Reclaim/`, apart from small view-model additions (e.g. History needs a journal query).
- Features that haven't shipped (M4–M8) get no UI until they ship. The scaffold is designed so they can drop in.

## 9. Open questions for the author
1. Branching: start `ui-overhaul` from `m2-messages` (Clean Up Messages lives there), or close/merge M2 into `main` first?
2. Phase 0 mockups: HTML (fast to iterate, clickable) or straight to SwiftUI previews?
3. Is "Home + Free Up Space + Your Storage + History" the right sidebar, or should the simple jobs live only on Home (no sidebar for them)?
4. Name and tone: plain ("Make Videos Smaller") vs short ("Shrink Videos")?
