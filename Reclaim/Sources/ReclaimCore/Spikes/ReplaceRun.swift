import Foundation

/// M3 dev runner for the replace engine on the test set (DEVELOPMENT.md). `replace` plans and
/// runs every visible test copy that has no journal item yet, up to assetVerified (nothing is
/// deleted); `deleteOriginals` deletes the originals of verified items (system confirmation);
/// `report` prints the journal.
public enum ReplaceRun {
    public static func replace(into r: SpikeReport, preset: ReencodeProfile.Preset, crashAt: ReplaceEngine.CrashPoint? = nil,
                               status: @escaping @Sendable (String) -> Void) async {
        r.section("Replace test set — \(preset.title)")
        do {
            let journal = try ReplaceJournal()
            var options = ReplaceEngine.Options(); options.crashAt = crashAt
            let engine = ReplaceEngine(journal: journal, options: options)
            // Resume anything unfinished first.
            for batch in Set(try journal.unfinished().map(\.batch)).sorted() {
                r.add("Resuming batch \(batch)")
                await engine.run(batch: batch, progress: textProgress(status))
            }
            let journaled = Set(try journal.items().filter { $0.state != .failed && $0.state != .reverted }.map(\.sourceID))
            let candidates = try engine.registry.load()
                .filter { !$0.note.hasPrefix("replacement") && !journaled.contains($0.localIdentifier) }
                .map(\.localIdentifier)
                .filter { ReplaceEngine.fetch($0) != nil }
            guard !candidates.isEmpty else { r.add("No test copies left to replace."); report(into: r, journal: journal); return }
            let batch = try engine.plan(candidates, preset: preset)
            r.add("Planned batch \(batch): \(candidates.count) item(s)")
            await engine.run(batch: batch, progress: textProgress(status))
            report(into: r, journal: journal, batch: batch)
        } catch {
            r.add("Failed: \(error)")
        }
    }

    static func textProgress(_ status: @escaping @Sendable (String) -> Void) -> @Sendable (ReplaceEngine.Progress) -> Void {
        { p in status("Item \(p.item): \(p.phase.rawValue)" + (p.fraction.map { " \(Int($0 * 100))%" } ?? "")) }
    }

    public static func deleteOriginals(into r: SpikeReport, crashAt: ReplaceEngine.CrashPoint? = nil) async {
        r.section("Delete originals of verified replacements")
        do {
            let journal = try ReplaceJournal()
            var options = ReplaceEngine.Options(); options.crashAt = crashAt
            let engine = ReplaceEngine(journal: journal, options: options)
            for batch in Set(try journal.items().filter { $0.state == .assetVerified || $0.state == .deleteRequested }.map(\.batch)).sorted() {
                let n = try await engine.deleteOriginals(batch: batch)
                r.add("Batch \(batch): \(n) original(s) moved to Recently Deleted")
            }
            report(into: r, journal: journal)
        } catch {
            r.add("Failed: \(error)")
        }
    }

    public static func report(into r: SpikeReport, journal: ReplaceJournal? = nil, batch: String? = nil) {
        guard let journal = journal ?? (try? ReplaceJournal()), let items = try? journal.items(batch: batch) else { return }
        r.add("")
        r.add("Journal: # | batch | preset | state | MB in → out | note")
        for i in items {
            let mbIn = (i.snapshot?.originalBytes ?? 0) / 1_000_000, mbOut = (i.outputBytes ?? 0) / 1_000_000
            r.add("\(i.id) | \(i.batch) | \(i.preset) | \(i.state.rawValue) | \(mbIn) → \(mbOut) | \(i.note ?? "")")
        }
        let saved = items.filter { $0.state == .done }.reduce(Int64(0)) { $0 + ($1.snapshot?.originalBytes ?? 0) - ($1.outputBytes ?? 0) }
        r.add("Saved by completed items: \(SpikeReport.gb(saved))")
    }
}
