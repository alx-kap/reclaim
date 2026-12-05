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
        guard let photos, !photos.assets.isEmpty, task == nil else { return }
        if state == .ready, loadedFrom == photos.scannedAt { return }
        let assets = photos.assets
        let scannedAt = photos.scannedAt
        if groups.isEmpty { state = .working("Looking for similar photos…", nil) }
        task = Task {
            let result = await Task.detached(priority: .utility) { () -> Result<[ScoredGroup], Error> in
                do {
                    let finder = SimilarityFinder(store: try SimilarityStore())
                    let found = try await finder.run(assets: assets) { p in
                        Task { @MainActor in self.progress(p) }
                    }
                    return .success(try await finder.scored(found, assets: assets) { p in
                        Task { @MainActor in self.progress(p) }
                    })
                } catch { return .failure(error) }
            }.value
            switch result {
            case .success(let scored):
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
        switch sort {
        // By Reclaim's suggested saving, which doesn't change while the person edits marks:
        // sorting by the current marks made a group jump away under the pointer.
        case .saving: return xs.sorted { (suggestedBytes($0), $0.id) > (suggestedBytes($1), $1.id) }
        case .newest: return xs.sorted { (date($0), $0.id) > (date($1), $1.id) }
        case .oldest: return xs.sorted { (date($0), $0.id) < (date($1), $1.id) }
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
}
