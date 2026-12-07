import AVFoundation
import Foundation
import Observation
import ReclaimCore

/// State of the Shrink Videos screen: candidates, quality choices, the queue and the
/// review-then-remove step. Owned by MainView so a running queue survives tab switches.
@MainActor @Observable
final class VideosModel {
    enum Status: Equatable {
        case idle
        case waiting
        case working(ReplaceEngine.Progress.Phase, Double?)
        case ready(saved: Int64)            // replacement made and checked; original still there
        case removing
        case undoing
        case done(saved: Int64)             // original moved to Recently Deleted
        case skipped(String)
        case failed(String)

        var isActive: Bool {
            switch self { case .waiting, .working, .removing, .undoing: true; default: false }
        }
        var isIdle: Bool { if case .idle = self { true } else { false } }
        /// Can be (re)started: never tried, or the last attempt failed.
        var isStartable: Bool {
            switch self { case .idle, .failed: true; default: false }
        }
    }

    enum PreviewState {
        case working(String, Double?)
        case ready(ReencodePreview.Result, ReencodeProfile.Preset)
        case failed(String)
    }

    private(set) var candidates: [VideoCandidate] = []
    /// A video another screen asked this one to show (Largest Items → Make Smaller).
    var pendingFocus: String?
    private(set) var loadError: String?
    private(set) var isLoading = false
    /// Batch quality; remembered between launches and set in Settings too.
    var defaultPreset: ReencodeProfile.Preset = ReencodeProfile.Preset(rawValue: UserDefaults.standard.string(forKey: "defaultPreset") ?? "") ?? .balanced {
        didSet { UserDefaults.standard.set(defaultPreset.rawValue, forKey: "defaultPreset") }
    }
    var overrides: [String: ReencodeProfile.Preset] = [:]
    var checked: Set<String> = []
    private(set) var status: [String: Status] = [:]
    /// Replacement id → saved bytes, for items whose original is gone.
    private(set) var shrunk: [String: Int64] = [:]
    private(set) var isRunning = false
    private(set) var isRemoving = false
    private(set) var previews: [String: PreviewState] = [:]
    private(set) var lastError: String?

    /// What the last run or removal did, shown until dismissed.
    struct Summary: Equatable {
        enum Kind { case run, removal }
        struct Line: Equatable, Identifiable { let id: String; let name: String; let reason: String }
        var kind: Kind
        var ready = 0
        var removed = 0
        var saved: Int64 = 0
        var skipped: [Line] = []
        var failed: [Line] = []
    }
    var summary: Summary?
    /// Finished replacements by day, for History.
    private(set) var history: [ReplaceHistory.Day] = []
    private var summarize: (Summary.Kind, Set<String>)?

    private var runTask: Task<Void, Never>?
    private var previewTasks: [String: Task<Void, Never>] = [:]
    private var journalToAsset: [Int64: String] = [:]
    private let journal = try? ReplaceJournal()

    // MARK: Sorting and filters

    enum SortOrder: String, CaseIterable, Identifiable {
        case saving = "Biggest Saving", size = "Largest", newest = "Newest", oldest = "Oldest"
        var id: String { rawValue }
    }
    enum AgeFilter: String, CaseIterable, Identifiable {
        case any = "Any Age", year = "Older Than 1 Year", threeYears = "Older Than 3 Years"
        var id: String { rawValue }
        var cutoff: Date? {
            switch self {
            case .any: nil
            case .year: Calendar.current.date(byAdding: .year, value: -1, to: Date())
            case .threeYears: Calendar.current.date(byAdding: .year, value: -3, to: Date())
            }
        }
    }
    enum SizeFilter: String, CaseIterable, Identifiable {
        case any = "Any Size", over100 = "Over 100 MB", over500 = "Over 500 MB", over1000 = "Over 1 GB"
        var id: String { rawValue }
        var minimum: Int64 {
            switch self { case .any: 0; case .over100: 100_000_000; case .over500: 500_000_000; case .over1000: 1_000_000_000 }
        }
    }

    var sortOrder: SortOrder = .saving
    var resolutionFilter: ReencodeProfile.Resolution?      // nil = all
    var ageFilter: AgeFilter = .any
    var sizeFilter: SizeFilter = .any
    var isFiltered: Bool { resolutionFilter != nil || ageFilter != .any || sizeFilter != .any }
    func clearFilters() { resolutionFilter = nil; ageFilter = .any; sizeFilter = .any }

    private func passesFilters(_ c: VideoCandidate) -> Bool {
        if let r = resolutionFilter, c.resolution != r { return false }
        if let cutoff = ageFilter.cutoff, (c.creationDate ?? .distantFuture) > cutoff { return false }
        return c.bytes >= sizeFilter.minimum
    }

    private func sorted(_ list: [VideoCandidate]) -> [VideoCandidate] {
        switch sortOrder {
        // By the estimate, not the measured size, so tiles don't jump around while videos are worked on.
        case .saving: list.sorted { ($0.bytes - (estimate($0) ?? $0.bytes), $1.id) > ($1.bytes - (estimate($1) ?? $1.bytes), $0.id) }
        case .size: list.sorted { $0.bytes > $1.bytes }
        case .newest: list.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        case .oldest: list.sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
        }
    }

    // MARK: Derived lists

    /// Every video that can be shrunk (ignores filters).
    var allEligible: [VideoCandidate] {
        candidates.filter { $0.excludedBecause == nil && shrunk[$0.id] == nil }
    }

    /// Eligible videos matching the filters, in the chosen order. Videos with work in progress
    /// always show, so a filter never hides something Reclaim is changing.
    var eligible: [VideoCandidate] {
        sorted(allEligible.filter { passesFilters($0) || !status(of: $0.id).isStartable })
    }
    var hiddenByFilters: Int { allEligible.count - eligible.count }
    var finished: [VideoCandidate] { candidates.filter { shrunk[$0.id] != nil } }
    var excluded: [VideoCandidate] {
        candidates.filter { $0.excludedBecause != nil && shrunk[$0.id] == nil && !isPendingReplacement($0.id) }
    }

    func preset(for id: String) -> ReencodeProfile.Preset { overrides[id] ?? defaultPreset }
    func status(of id: String) -> Status { status[id] ?? .idle }

    /// Checked videos that haven't been started.
    /// Unchecks every video that hasn't started; ones being worked on keep their state.
    func deselectAll() { checked = checked.filter { !status(of: $0).isStartable } }

    var selectedIdle: [VideoCandidate] { eligible.filter { checked.contains($0.id) && status(of: $0.id).isStartable } }
    /// Checked videos, whatever their state: the header's totals follow them through the run.
    var selectedAll: [VideoCandidate] { eligible.filter { checked.contains($0.id) || !status(of: $0.id).isStartable } }
    var selectedBytes: Int64 { selectedAll.reduce(0) { $0 + $1.bytes } }
    var selectedEstimate: Int64 { selectedAll.reduce(0) { $0 + (after($1) ?? $1.bytes) } }

    /// Size after shrinking: measured once a replacement exists, estimated before.
    func after(_ c: VideoCandidate) -> Int64? {
        switch status(of: c.id) {
        case .ready(let saved), .done(let saved): c.bytes - saved
        default: estimate(c)
        }
    }
    func isMeasured(_ c: VideoCandidate) -> Bool {
        switch status(of: c.id) { case .ready, .done: true; default: false }
    }
    var readyCount: Int { allEligible.filter { if case .ready = status(of: $0.id) { true } else { false } }.count }
    var readySavings: Int64 {
        allEligible.reduce(0) { total, c in if case .ready(let s) = status(of: c.id) { total + s } else { total } }
    }
    var pendingCount: Int {
        allEligible.filter { s in
            switch status(of: s.id) { case .waiting, .working: true; default: false }
        }.count
    }
    var totalSaved: Int64 { shrunk.values.reduce(0, +) }

    /// Estimate for a video: from its preview when one exists for the chosen preset, else from the table.
    func estimate(_ c: VideoCandidate) -> Int64? {
        if case .ready(let r, let p) = previews[c.id], p == preset(for: c.id) { return Int64(Double(c.bytes) * r.ratio) }
        return c.estimatedBytes(preset(for: c.id))
    }

    private var replacementsInProgress: Set<String> = []
    private func isPendingReplacement(_ id: String) -> Bool { replacementsInProgress.contains(id) }

    // MARK: Loading

    func refresh() {
        // Reading candidates uses PhotoKit, which would make macOS ask for access on its own.
        guard PhotoLibraryAccess.isGranted else { return }
        guard let journal else { loadError = "Reclaim couldn't open its journal."; return }
        isLoading = candidates.isEmpty
        Task.detached { [journal] in
            let result = Result { try ReencodeCandidates.load(journal: journal) }
            let items = (try? journal.items()) ?? []
            await MainActor.run { self.apply(result, items) }
        }
    }

    private func apply(_ result: Result<[VideoCandidate], Error>, _ items: [ReplaceJournal.Item]) {
        isLoading = false
        history = ReplaceHistory.days(items)
        switch result {
        case .success(let c): candidates = c; loadError = nil
        case .failure(let e): loadError = "\(e)"; return
        }
        // Latest journal item per original decides its status; done items credit the replacement.
        var newStatus: [String: Status] = [:]
        var newShrunk: [String: Int64] = [:]
        var pending: Set<String> = []
        for item in items {
            journalToAsset[item.id] = item.sourceID
            let saved = max(0, (item.snapshot?.originalBytes ?? 0) - (item.outputBytes ?? 0))
            switch item.state {
            case .planned, .downloaded, .transformed, .fileVerified, .creating, .created:
                newStatus[item.sourceID] = .waiting
            case .assetVerified, .deleteRequested:
                newStatus[item.sourceID] = .ready(saved: saved)
                if let n = item.newID { pending.insert(n) }
            case .done:
                if let n = item.newID { newShrunk[n] = saved }
            case .skipped:
                newStatus[item.sourceID] = .skipped(item.note ?? "Skipped")
            case .failed:
                newStatus[item.sourceID] = .failed(item.note ?? "Failed")
            case .reverting:
                newStatus[item.sourceID] = .undoing
            case .reverted:
                newStatus[item.sourceID] = nil     // original kept, can be shrunk again
            }
        }
        // Keep live progress for items being worked on right now.
        for (id, s) in status { if case .working = s, newStatus[id] == .waiting { newStatus[id] = s } }
        if isRemoving { for (id, s) in newStatus { if case .ready = s { newStatus[id] = .removing } } }
        status = newStatus
        shrunk = newShrunk
        replacementsInProgress = pending
        if let (kind, ids) = summarize, !isRunning, !isRemoving {
            summarize = nil
            summary = makeSummary(kind, ids, items)
        }
    }

    private func makeSummary(_ kind: Summary.Kind, _ ids: Set<String>, _ items: [ReplaceJournal.Item]) -> Summary {
        var s = Summary(kind: kind)
        let latest = Dictionary(items.map { ($0.sourceID, $0) }, uniquingKeysWith: { _, b in b })
        let names = Dictionary(candidates.map { ($0.id, $0.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? $0.filename) },
                               uniquingKeysWith: { a, _ in a })
        for id in ids {
            guard let item = latest[id] else { continue }
            let name = names[id] ?? item.snapshot?.originalFilename ?? "Video"
            let saved = max(0, (item.snapshot?.originalBytes ?? 0) - (item.outputBytes ?? 0))
            switch item.state {
            case .assetVerified: s.ready += 1; s.saved += saved
            case .done: s.removed += 1; s.saved += saved
            case .skipped: s.skipped.append(.init(id: id, name: name, reason: item.note ?? "")) 
            case .failed: s.failed.append(.init(id: id, name: name, reason: item.note ?? ""))
            default: break
            }
        }
        return s
    }

    // MARK: Queue

    func start() {
        guard let journal, !isRunning else { return }
        let entries = selectedIdle.map { (id: $0.id, preset: preset(for: $0.id)) }
        lastError = nil
        summary = nil
        isRunning = true
        for e in entries { status[e.id] = .waiting }
        let runIDs = Set(entries.map(\.id)).union(allEligible.filter { status(of: $0.id) == .waiting }.map(\.id))
        runTask = Task {
            let engine = ReplaceEngine(journal: journal)
            do {
                var batches = Set(try journal.unfinished().filter { $0.state != .assetVerified && $0.state != .deleteRequested }.map(\.batch))
                if !entries.isEmpty { batches.insert(try engine.plan(entries)) }
                refreshJournalMap()
                for batch in batches.sorted() {
                    if Task.isCancelled { break }
                    await engine.run(batch: batch) { p in Task { @MainActor in self.handle(p) } }
                }
            } catch {
                lastError = "\(error)"
            }
            isRunning = false
            runTask = nil
            summarize = (.run, runIDs)
            refresh()
        }
    }

    /// Stops after the current step; the journal keeps everything, Resume continues.
    func pause() { runTask?.cancel() }

    /// Unfinished work from an earlier run (paused, quit or crashed).
    var canResume: Bool {
        !isRunning && allEligible.contains { status(of: $0.id) == .waiting }
    }

    private func refreshJournalMap() {
        for item in (try? journal?.items()) ?? [] { journalToAsset[item.id] = item.sourceID }
    }

    private func handle(_ p: ReplaceEngine.Progress) {
        guard let id = journalToAsset[p.item] else { return }
        if p.phase == .finished { refresh(); return }
        status[id] = .working(p.phase, p.fraction)
        if p.fraction == nil { refresh() }   // a phase started: pick up journal changes
    }

    // MARK: Remove originals

    func removeOriginals() {
        guard let journal, !isRemoving else { return }
        isRemoving = true
        summary = nil
        let removing = Set(allEligible.filter { if case .ready = status(of: $0.id) { true } else { false } }.map(\.id))
        for c in allEligible { if case .ready = status(of: c.id) { status[c.id] = .removing } }
        Task {
            let engine = ReplaceEngine(journal: journal)
            do {
                let batches = Set(try journal.items().filter { $0.state == .assetVerified || $0.state == .deleteRequested }.map(\.batch))
                for batch in batches.sorted() { try await engine.deleteOriginals(batch: batch) }
            } catch {
                lastError = error.localizedDescription
            }
            isRemoving = false
            summarize = (.removal, removing)
            refresh()
        }
    }

    // MARK: Check and undo a ready video

    enum FullCompareState {
        case loading
        case ready(original: AVAsset, new: AVAsset, newBytes: Int64)
        case failed(String)
    }
    private(set) var fullCompare: [String: FullCompareState] = [:]

    /// Loads the original and its new copy from Photos for a full-length comparison.
    func loadFullCompare(_ id: String) {
        guard let journal, let item = try? journal.latest(forSource: id), let newID = item.newID else { return }
        fullCompare[id] = .loading
        Task {
            do {
                async let a = PhotosVideo.asset(id)
                async let b = PhotosVideo.asset(newID)
                let (original, new) = try await (a, b)
                fullCompare[id] = .ready(original: original, new: new, newBytes: item.outputBytes ?? 0)
            } catch {
                fullCompare[id] = .failed(error.localizedDescription)
            }
        }
    }

    func closeFullCompare(_ id: String) { fullCompare[id] = nil }

    /// Plays one video from Photos (used for shrunk videos, whose original is gone).
    private(set) var playback: [String: FullCompareState] = [:]

    func loadPlayback(_ id: String) {
        playback[id] = .loading
        Task {
            do {
                let a = try await PhotosVideo.asset(id)
                playback[id] = .ready(original: a, new: a, newBytes: 0)
            } catch {
                playback[id] = .failed(error.localizedDescription)
            }
        }
    }

    func closePlayback(_ id: String) { playback[id] = nil }

    /// Deletes the new copy and keeps the original (Photos asks to confirm).
    func undo(_ id: String) {
        guard let journal, let item = try? journal.latest(forSource: id) else { return }
        status[id] = .undoing
        Task {
            do { try await ReplaceEngine(journal: journal).undo(itemID: item.id) }
            catch { lastError = error.localizedDescription }
            refresh()
        }
    }

    // MARK: Preview

    func makePreview(_ id: String) {
        let preset = preset(for: id)
        previewTasks[id]?.cancel()
        previews[id] = .working("Preparing", nil)
        previewTasks[id] = Task {
            do {
                let r = try await ReencodePreview.make(id: id, preset: preset) { text, f in
                    Task { @MainActor in
                        // Updates arrive out of order; never step back to an earlier stage.
                        guard case .working(let current, _) = self.previews[id],
                              Self.stage(text) >= Self.stage(current) else { return }
                        self.previews[id] = .working(text, f)
                    }
                }
                previews[id] = .ready(r, preset)
            } catch is CancellationError {
                previews[id] = nil
            } catch {
                previews[id] = .failed("\(error)")
            }
        }
    }

    private static func stage(_ text: String) -> Int {
        text.hasPrefix("Downloading") ? 1 : text.hasPrefix("Encoding") ? 2 : text.hasPrefix("Comparing") ? 3 : 0
    }

    func cancelPreview(_ id: String) { previewTasks[id]?.cancel(); previews[id] = nil }
}
