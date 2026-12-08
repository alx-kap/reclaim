import Foundation
import Observation
import ReclaimCore

/// State of the Similar Photos screen (M4): the scored groups, and the person's decisions.
/// Reclaim's pick is a suggestion; `review` holds the final say. Owned by the app so the
/// work survives switching screens.
@MainActor @Observable
final class SimilarModel {
    enum LoadState: Equatable {
        case idle
        case working(String, Double?)
        case ready
        case failed(String)
    }

    enum Sort: String, CaseIterable, Identifiable {
        case saving = "Biggest Saving", newest = "Newest", oldest = "Oldest"
        var id: String { rawValue }
    }

    private(set) var state: LoadState = .idle
    private(set) var groups: [ScoredGroup] = []
    private(set) var assets: [String: AssetRecord] = [:]
    private(set) var review = SimilarReview.load()
    var sort: Sort = .saving
    private var task: Task<Void, Never>?
    private var loadedFrom: Date?

    // MARK: Loading

    /// Finds and scores groups from the library index. Cheap when the cache is warm (< 1 s);
    /// the first run renders every grouped photo (a minute or two).
    func load(from photos: AuditIndexer.PhotosData?) {
        if DemoLibrary.isActive {
            guard state != .ready else { return }
            let demo = DemoLibrary.similarGroups()
            assets = Dictionary(demo.assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
            groups = demo.groups
            state = .ready
            return
        }
        guard PhotoLibraryAccess.isGranted, let photos, !photos.assets.isEmpty, task == nil else { return }
        if state == .ready, loadedFrom == photos.scannedAt { return }
        let rawAssets = photos.assets
        let scannedAt = photos.scannedAt
        if groups.isEmpty { state = .working("Looking for similar photos…", nil) }
        task = Task {
            let result = await Task.detached(priority: .utility) { () -> Result<([AssetRecord], [ScoredGroup]), Error> in
                do {
                    let assets = SimilarityFinder.discountingScaffolding(rawAssets)
                    let finder = SimilarityFinder(store: try SimilarityStore())
                    let found = try await finder.run(assets: assets) { p in
                        Task { @MainActor in self.progress(p) }
                    }
                    return .success((assets, try await finder.scored(found, assets: assets) { p in
                        Task { @MainActor in self.progress(p) }
                    }))
                } catch { return .failure(error) }
            }.value
            switch result {
            case .success(let (assets, scored)):
                self.assets = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
                self.groups = scored
                self.state = .ready
                self.loadedFrom = scannedAt
            case .failure(let error):
                if self.groups.isEmpty { self.state = .failed(error.localizedDescription) }
            }
            self.task = nil
        }
    }

    private func progress(_ p: SimilarityFinder.Progress) {
        guard groups.isEmpty, p.total > 0 else { return }
        let text = switch p.phase {
        case .photos: "Comparing photos…"
        case .videos: "Comparing videos…"
        case .scoring: "Picking the best shots…"
        }
        state = .working("\(text) \(p.done.formatted()) of \(p.total.formatted())", Double(p.done) / Double(p.total))
    }

    // MARK: Lists

    /// Groups with something to decide: at least one member that may be removed. Groups made
    /// only of protected items (favorites, edited, album) are left out.
    var reviewable: [ScoredGroup] { groups.filter { !$0.proposed.isEmpty || review.decision(for: $0) != nil } }

    func list(confirmed: Bool, kind: SimilarGroup.Kind) -> [ScoredGroup] {
        let xs = reviewable.filter { $0.group.kind == kind && review.isConfirmed($0) == confirmed }
        // Each key is worked out once per group, not again in every comparison.
        switch sort {
        // By Reclaim's suggested saving, which doesn't change while the person edits marks:
        // sorting by the current marks made a group jump away under the pointer.
        case .saving: return xs.map { (suggestedBytes($0), $0) }.sorted { ($0.0, $0.1.id) > ($1.0, $1.1.id) }.map(\.1)
        case .newest: return xs.map { (date($0), $0) }.sorted { ($0.0, $0.1.id) > ($1.0, $1.1.id) }.map(\.1)
        case .oldest: return xs.map { (date($0), $0) }.sorted { ($0.0, $0.1.id) < ($1.0, $1.1.id) }.map(\.1)
        }
    }

    var toReviewCount: Int { reviewable.filter { !review.isConfirmed($0) }.count }
    var doneCount: Int { reviewable.filter { review.isConfirmed($0) }.count }

    // MARK: Per group

    func keep(_ g: ScoredGroup) -> Set<String> { review.keep(for: g) }
    func isConfirmed(_ g: ScoredGroup) -> Bool { review.isConfirmed(g) }
    func toRemove(_ g: ScoredGroup) -> [String] { g.group.assetIDs.filter { !keep(g).contains($0) } }
    func removeBytes(_ g: ScoredGroup) -> Int64 { toRemove(g).reduce(0) { $0 + (assets[$1]?.knownBytes ?? 0) } }
    func suggestedBytes(_ g: ScoredGroup) -> Int64 { g.proposed.reduce(0) { $0 + (assets[$1.assetID]?.knownBytes ?? 0) } }
    func date(_ g: ScoredGroup) -> Date { g.group.assetIDs.first.flatMap { assets[$0]?.creationDate } ?? .distantPast }
    func pick(_ id: String, in g: ScoredGroup) -> ShotPick? { g.picks.first { $0.assetID == id } }

    /// Whether the person changed Reclaim's suggestion.
    func isChanged(_ g: ScoredGroup) -> Bool { keep(g) != Set(g.keepers.map(\.assetID)) }

    func toggle(_ id: String, in g: ScoredGroup) { if review.toggle(id, in: g) { save() } }
    func confirm(_ g: ScoredGroup) { review.confirm(g); save() }
    func keepAll(_ g: ScoredGroup) { review.keepAll(g); save() }
    func reopen(_ g: ScoredGroup) { review.reopen(g); save() }
    func reset(_ g: ScoredGroup) { review.reset(g); save() }

    /// Confirms Reclaim's suggestion (or the marks already made) for every group still to review.
    func confirmAll() {
        for g in reviewable where !review.isConfirmed(g) { review.confirm(g) }
        save()
    }

    // MARK: Totals

    /// What removing every proposed photo would free, groups to review and confirmed together.
    var possibleBytes: Int64 { reviewable.reduce(0) { $0 + removeBytes($1) } }
    /// Confirmed and ready to remove.
    var confirmedRemoveIDs: [String] { reviewable.filter(isConfirmed).flatMap(toRemove) }
    var confirmedBytes: Int64 { confirmedRemoveIDs.reduce(0) { $0 + (assets[$1]?.knownBytes ?? 0) } }
    var agreement: (agreed: Int, total: Int) { review.agreement(in: groups) }

    private func save() { try? review.save() }

    // MARK: Removing (M4 step 5)

    enum RemoveState: Equatable {
        case idle, removing
        case finished(SimilarRemover.Result)
        case failed(String)
    }

    private(set) var removeState: RemoveState = .idle
    /// Items the test-set guard lets Reclaim change (removal is limited to test copies for now).
    private(set) var allowed: Set<String> = []
    private(set) var history: [ReplaceHistory.Day] = []
    var totalFreed: Int64 { history.reduce(0) { $0 + $1.savedBytes } }

    /// Confirmed groups that can be removed now: something to remove, and every member passes
    /// the guard (the kept photo may take over favorites and albums, so it counts too). Test
    /// copies of a video can share a group with the real video (duplicates ignore dates); such
    /// mixed groups are never removable.
    var removable: [ScoredGroup] {
        reviewable.filter { isConfirmed($0) && !toRemove($0).isEmpty && $0.group.assetIDs.allSatisfy(allowed.contains) }
    }
    var removableIDs: [String] { removable.flatMap(toRemove) }
    var removableBytes: Int64 { removableIDs.reduce(0) { $0 + (assets[$1]?.knownBytes ?? 0) } }
    /// Confirmed and marked, but outside the test albums.
    var heldBackCount: Int { confirmedRemoveIDs.count - removableIDs.count }

    func refreshAllowed() {
        let ids = reviewable.filter(isConfirmed).flatMap(\.group.assetIDs)
        Task.detached(priority: .utility) {
            let ok = TestSetGuard.allowed(ids)
            let days = (try? SimilarRemover().journal.items().filter { $0.preset == "remove-similar" }).map { ReplaceHistory.days($0) } ?? []
            await MainActor.run { self.allowed = ok; self.history = days }
        }
    }

    /// Removes what's marked Remove in every removable group (Reclaim's confirmation comes first,
    /// in the view; Photos asks again). Returns true when something was removed.
    @discardableResult
    func removeConfirmed() async -> Bool {
        guard removeState != .removing else { return false }
        let groups = removable
        let plan = groups.map { g in
            SimilarRemoval.Group(groupID: g.id, keep: g.group.assetIDs.filter { keep(g).contains($0) }, remove: toRemove(g))
        }
        let bytes = Dictionary(plan.flatMap(\.remove).map { ($0, assets[$0]?.knownBytes ?? 0) }, uniquingKeysWith: { a, _ in a })
        removeState = .removing
        let outcome = await Task.detached { () -> Result<SimilarRemover.Result, Error> in
            do { return .success(try await SimilarRemover().remove(plan, bytes: bytes)) } catch { return .failure(error) }
        }.value
        switch outcome {
        case .success(let r):
            removeState = .finished(r)
            let gone = Set(r.removed)
            // Finished groups leave the screen; their decisions are done with.
            for g in groups where toRemove(g).allSatisfy(gone.contains) { review.reset(g) }
            removeFinished(gone)
            save()
            refreshAllowed()
            return !r.removed.isEmpty
        case .failure(let e):
            removeState = .failed("\(e)")
            return false
        }
    }

    private func removeFinished(_ gone: Set<String>) {
        groups.removeAll { g in g.group.assetIDs.contains(where: gone.contains) }
    }

    func dismissRemoveResult() { removeState = .idle }
}
