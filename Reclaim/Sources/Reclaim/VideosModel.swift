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
        case cancelling
        case ready(saved: Int64)            // replacement made and checked; original still there
        case removing
        case undoing
        case done(saved: Int64)             // original moved to Recently Deleted
        case skipped(String)
        case failed(String)

        var isActive: Bool {
            switch self { case .waiting, .working, .cancelling, .removing, .undoing: true; default: false }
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

    /// What is being worked on and what comes next.
    private(set) var queue = ReplaceQueue()
    private var cancelling: Set<String> = []
    private var pausedByUser = false
    private var runIDs: Set<String> = []
    /// Tried in this run; one that comes back unfinished stops the run instead of looping.
    private var attempted: Set<String> = []
    private var refreshIssued = 0
    private var refreshApplied = 0

    private var runTask: Task<Void, Never>?
    private var itemTask: Task<Void, Never>?
    private var previewTasks: [String: Task<Void, Never>] = [:]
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
    /// Videos left in the queue, counting the current one. Before the first is journaled, the ones asked for.
    var pendingCount: Int {
        queue.isEmpty ? allEligible.filter { status(of: $0.id) == .waiting }.count : queue.ids.count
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
        if DemoLibrary.isActive { candidates = DemoLibrary.videoCandidates(); return }
        // Reading candidates uses PhotoKit, which would make macOS ask for access on its own.
        guard PhotoLibraryAccess.isGranted else { return }
        guard let journal else { loadError = "Reclaim couldn't open its journal."; return }
        isLoading = candidates.isEmpty
        refreshIssued += 1
        let number = refreshIssued
        Task.detached { [journal] in
            let result = Result { try ReencodeCandidates.load(journal: journal) }
            let items = (try? journal.items()) ?? []
            await MainActor.run {
                // Loads can finish out of order; never go back to an older picture.
                guard number > self.refreshApplied else { return }
                self.refreshApplied = number
                self.apply(result, items)
            }
        }
    }

    /// Refreshes after this model changed the journal: loads already under way are out of date.
    private func refreshAfterChange() {
        refreshApplied = refreshIssued
        refresh()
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
            case .reverted, .cancelled:
                newStatus[item.sourceID] = nil     // original kept, can be shrunk again
            }
        }
        // Keep live progress for items being worked on right now.
        if let id = queue.current, case .working? = status[id], newStatus[id] == .waiting { newStatus[id] = status[id] }
        var seen = Set<String>()
        queue.sync(items.map(\.sourceID).filter {
            (newStatus[$0] == .waiting || $0 == queue.current) && !cancelling.contains($0) && seen.insert($0).inserted
        })
        for id in cancelling { newStatus[id] = .cancelling }
        if isRemoving { for (id, s) in newStatus { if case .ready = s { newStatus[id] = .removing } } }
        status = newStatus
        shrunk = newShrunk
        replacementsInProgress = pending
        if let (kind, ids) = summarize, !isRunning, !isRemoving {
            summarize = nil
            let new = makeSummary(kind, ids, items)
            // Paused or cancelled before anything finished: nothing to report.
            summary = kind == .run && new.ready == 0 && new.skipped.isEmpty && new.failed.isEmpty ? nil : new
        }
    }

    func dismissError() { lastError = nil }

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

    /// Paused, or left over from when Reclaim last quit.
    var isPaused: Bool { !isRunning && !queue.isEmpty }
    var isPausing: Bool { isRunning && pausedByUser && !isCancellingAll }
    /// Everything was cancelled and the current step is winding down.
    var isCancellingAll: Bool {
        guard let id = queue.current else { return false }
        return queue.waiting.isEmpty && cancelling.contains(id)
    }
    /// Checked videos that can join a queue that already exists. Not ones that just failed in it.
    var addable: [VideoCandidate] { selectedIdle.filter { status(of: $0.id).isIdle } }

    func video(_ id: String) -> VideoCandidate? { candidates.first { $0.id == id } }

    /// Starts the checked videos, after any that are still waiting.
    func start() { run(adding: selectedIdle) }

    /// Continues a paused queue as it is.
    func resume() { run(adding: []) }

    private func run(adding videos: [VideoCandidate]) {
        guard !isRunning else { return }
        lastError = nil
        summary = nil
        isRunning = true
        pausedByUser = false
        attempted = []
        runIDs = Set(queue.ids)
        runTask = Task {
            await plan(videos)
            await workThroughQueue()
            isRunning = false
            runTask = nil
            summarize = (.run, runIDs)
            refreshAfterChange()
        }
    }

    /// Adds the checked videos to the end of the queue; a paused queue stays paused.
    func addToQueue() {
        let videos = addable, wasRunning = isRunning
        Task {
            await plan(videos)
            // The last video finished in the meantime: carry on with the new ones.
            if wasRunning && !isRunning && !pausedByUser { resume() }
        }
    }

    private func plan(_ videos: [VideoCandidate]) async {
        guard let journal, !videos.isEmpty else { return }
        let entries = videos.map { (id: $0.id, preset: preset(for: $0.id)) }
        let ids = Set(entries.map(\.id))
        for id in ids { status[id] = .waiting }
        attempted.subtract(ids)
        runIDs.formUnion(ids)
        if DemoLibrary.isActive { queue.append(entries.map(\.id)); return }
        do {
            let current = queue.ids.first
            let planned = try await Task.detached {
                let existing = try current.flatMap { try journal.latest(forSource: $0)?.batch }
                let batch = try ReplaceEngine(journal: journal).plan(entries, into: existing)
                return try journal.items(batch: batch).filter { $0.state == .planned && ids.contains($0.sourceID) }.map(\.sourceID)
            }.value
            queue.append(planned)
        } catch {
            lastError = "\(error)"
        }
        refreshAfterChange()
    }

    private func workThroughQueue() async {
        while !Task.isCancelled, let id = queue.startNext() {
            guard attempted.insert(id).inserted else { queue.pause(); return }
            let work = Task { await self.work(on: id) }
            itemTask = work
            await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            itemTask = nil
            if cancelling.contains(id) {
                await drop([id])
                queue.finishCurrent()
            } else if Task.isCancelled {
                queue.pause()
                if case .working = status[id] { status[id] = .waiting }
            } else {
                queue.finishCurrent()
                // The engine deleted the preview's files with the rest.
                if case .ready = previews[id] { previews[id] = nil }
            }
            refreshAfterChange()
        }
    }

    private func work(on id: String) async {
        if DemoLibrary.isActive { await demoWork(on: id); return }
        guard let journal, let item = try? journal.latest(forSource: id) else { return }
        await ReplaceEngine(journal: journal).run(itemID: item.id) { p in
            Task { @MainActor in self.handle(id, p) }
        }
    }

    private func handle(_ id: String, _ p: ReplaceEngine.Progress) {
        // Updates can arrive late, after the video finished or was cancelled.
        guard queue.current == id, !cancelling.contains(id), p.phase != .finished else { return }
        status[id] = .working(p.phase, p.fraction)
        if p.fraction == nil { refresh() }   // a phase started: pick up journal changes
    }

    /// Stops at the next safe point; the journal keeps everything, Resume continues.
    func pause() {
        pausedByUser = true
        runTask?.cancel()
    }

    // MARK: Cancel and reorder

    /// Takes one video out of the queue, stopping it if it is being worked on.
    func cancel(_ id: String) {
        checked.remove(id)
        cancel([id])
    }

    /// Stops and empties the queue. The videos stay checked, so starting again is one click.
    func cancelAll() { cancel(queue.ids) }

    private func cancel(_ ids: [String]) {
        let ids = ids.filter { queue.ids.contains($0) && !cancelling.contains($0) }
        for id in ids {
            cancelling.insert(id)
            status[id] = .cancelling
            queue.remove(id)      // not the current one; that leaves when its step has stopped
        }
        if let id = queue.current, ids.contains(id) { itemTask?.cancel() }
        let waiting = ids.filter { $0 != queue.current }
        guard !waiting.isEmpty else { return }
        Task { await drop(waiting); refreshAfterChange() }
    }

    /// Journals videos as cancelled and deletes their temp files. None may be running.
    private func drop(_ ids: [String]) async {
        for id in ids { await discardPreview(id) }
        if let journal, !DemoLibrary.isActive {
            do {
                try await Task.detached {
                    let engine = ReplaceEngine(journal: journal)
                    for id in ids { if let item = try journal.latest(forSource: id) { try engine.cancel(itemID: item.id) } }
                }.value
            } catch {
                lastError = "\(error)"
            }
        }
        for id in ids {
            cancelling.remove(id)
            attempted.remove(id)
            if status[id] == .cancelling { status[id] = nil }
        }
    }

    func moveWaiting(from source: IndexSet, to destination: Int) { queue.moveWaiting(from: source, to: destination) }
    func moveToFront(_ id: String) { queue.moveToFront(id) }

    /// Deletes temp files an earlier quit or crash left behind.
    func cleanUpLeftovers() {
        guard let journal, !DemoLibrary.isActive else { return }
        Task.detached(priority: .utility) { try? WorkCleaner.sweep(journal: journal) }
    }

    /// Demo mode: plays through the steps without touching Photos.
    private func demoWork(on id: String) async {
        for phase in [ReplaceEngine.Progress.Phase.downloading, .encoding, .checkingFile, .adding, .checkingItem] {
            for step in 0..<50 {
                guard !Task.isCancelled else { return }
                let hasFraction = phase == .downloading || phase == .encoding
                if !cancelling.contains(id) { status[id] = .working(phase, hasFraction ? Double(step) / 50 : nil) }
                if !hasFraction && step > 5 { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        if let v = video(id) { status[id] = .ready(saved: max(0, v.bytes - (estimate(v) ?? v.bytes))) }
    }

    // MARK: Remove originals

    func removeOriginals() {
        guard let journal, !isRemoving, !DemoLibrary.isActive else { return }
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
        let previous = previewTasks[id]
        previous?.cancel()
        previews[id] = .working("Preparing", nil)
        previewTasks[id] = Task {
            await previous?.value     // it deletes its partial files, which have the same names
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
            } catch {
                // Cancelled: whoever cancelled it has already set what to show.
                if !(error is CancellationError || Task.isCancelled) { previews[id] = .failed("\(error)") }
            }
        }
    }

    private static func stage(_ text: String) -> Int {
        text.hasPrefix("Downloading") ? 1 : text.hasPrefix("Encoding") ? 2 : text.hasPrefix("Comparing") ? 3 : 0
    }

    func cancelPreview(_ id: String) {
        previews[id] = nil
        Task { await discardPreview(id) }
    }

    /// Stops a video's preview and deletes its files, including the downloaded original.
    private func discardPreview(_ id: String) async {
        let task = previewTasks[id]
        task?.cancel()
        await task?.value
        guard previewTasks[id] == task else { return }    // a new preview was started meanwhile
        previewTasks[id] = nil
        previews[id] = nil
        await Task.detached { ReencodePreview.clear(id: id) }.value
    }
}
