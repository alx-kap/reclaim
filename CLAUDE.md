# Reclaim — guide for coding agents

Reclaim is a native macOS app (SwiftUI, Swift 6 toolchain, macOS 15+) that helps people free iCloud storage used by **Photos** and **Messages**, by deleting *and* by non-destructive means (re-encoding, format conversion, archiving). Free and open source, distributed on GitHub (not the Mac App Store, because reading Messages needs Full Disk Access).

## Start here
1. Read `docs/PLAN.md` — product plan, milestones and the **Status** section (what's done, what's next). Work on the first unchecked milestone unless told otherwise.
2. Read `docs/ARCHITECTURE.md` before touching PhotoKit, Messages (chat.db), Vision or video code. It records the platform facts and constraints we already researched; don't re-research them.
3. `docs/DEVELOPMENT.md` covers building, signing and permissions.
4. `docs/research/competitors.md` is the competitor analysis (Dec 2026). Consult it for product decisions, not for code.

## Build & test
```bash
cd Reclaim && ./build.sh          # dev build, guard on: ~/Library/Caches/Reclaim/build/Reclaim.app
./release.sh                      # public build, guard lifted: ~/Library/Caches/Reclaim/dist/Reclaim.zip
open ~/Library/Caches/Reclaim/build/Reclaim.app
cd Reclaim && swift test --scratch-path ~/Library/Caches/Reclaim/swiftpm-test
```
SwiftPM scratch paths live in `~/Library/Caches/Reclaim/` because this repo is inside iCloud Drive (codesign fails on iCloud xattrs, and build output must not sync). Never put build output, caches, downloaded originals or temp media inside the repo.

## Layout
- `Reclaim/Sources/ReclaimCore/` — all logic (scanners, models, scoring, replace engine, persistence). No SwiftUI imports. Unit-test it.
- `Reclaim/Sources/Reclaim/` — SwiftUI app: views and `@Observable` view models only.
- `Reclaim/Support/Info.plist` — bundle info and privacy usage strings. Add a usage string before using any new protected API.
- No third-party dependencies (same rule as the author's DiskTree app). Use system frameworks; SQLite via `import SQLite3`.

## Safety rules (non-negotiable)
- **Messages: read-only, always.** Never write to `~/Library/Messages/chat.db` or delete/move files in `~/Library/Messages/Attachments`. Doing so doesn't free iCloud space and can corrupt Messages. Read a *copy* of the database (see ARCHITECTURE.md). Deletion is always handed off to the Messages app / System Settings.
- **Photos: nothing is deleted or replaced without an explicit user confirmation step in our UI**, followed by Apple's own system confirmation. Deletions go to Recently Deleted.
- **Replace = create new → verify → then delete original.** Never delete an original whose replacement hasn't been created *and* verified (see "Replace engine" in ARCHITECTURE.md). Every replace/delete is written to the action journal first.
- Never auto-select favorites, hidden items, edited items or items in user albums for removal; they may be offered, never pre-checked.
- Skip (don't transform) media types we can't round-trip safely: slo-mo, Cinematic, spatial, ProRes/Log, Shared Library items not owned by the user — unless the milestone explicitly adds support.
- The author's own library is large (≈400 GB Photos, ≈217 GB Messages). Destructive features (replace, delete) may only touch (decided by the author 2026-12-04; DEVELOPMENT.md explains how):
  - **imported test copies in the "Reclaim Test" album** that are in the test-set registry Reclaim wrote when it imported them, and
  - **the author's trial set:** videos the author put in the **"Reclaim Trial"** album themselves, at most 25 originals, for the M3 20-video run (plus Reclaim's replacements of them).
  The `TestSetGuard` in code enforces it before every change. Never add items to "Reclaim Trial" yourself, never weaken or bypass the guard, and never raise the limit without the author asking. The author lifted it for public release builds only (2026-12-07, M9): `release.sh` compiles with `RECLAIM_RELEASE`, which sets `TestSetGuard.isLifted`. Dev builds (`build.sh`) and tests must stay locked; never define that flag anywhere else.

## Conventions
- Sizes shown to users use decimal units (`ByteFormat.string`), matching Apple's iCloud figures.
- Long work (scans, downloads, encodes) runs off the main actor, is cancellable, and reports progress.
- Keep `docs/PLAN.md` → **Status** up to date at the end of each work session: tick finished tasks, add findings from spikes, note what's next. Record new platform facts in ARCHITECTURE.md.
- Commit in small steps on a branch per milestone (`m1-audit`, …). Don't push or publish releases unless asked.
