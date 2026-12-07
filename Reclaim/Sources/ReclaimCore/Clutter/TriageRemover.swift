import Foundation
import Photos

/// Deletes the items the person marked Delete in quick triage and then confirmed (M5). Same
/// rules as the other removers (CLAUDE.md → Safety rules): `TestSetGuard` before the change,
/// journaled first (triage-journal.sqlite), one system-confirmed deletion into Recently Deleted.
/// Nothing is carried over: triage removes whole items, it doesn't merge them into another.
public final class TriageRemover: @unchecked Sendable {
    public static var journalURL: URL { ReclaimPaths.support.appending(path: "triage-journal.sqlite") }
    public static let preset = "remove-triage"

    public struct Result: Sendable, Equatable {
        public var removed: [String] = []
        public var freedBytes: Int64 = 0
        /// Removal didn't happen (Photos' dialog cancelled, or an error); nothing was deleted.
        public var notRemoved: String?
        /// Items left out, with why.
        public var skipped: [String: String] = [:]
    }

    public let journal: ReplaceJournal
    let registry: TestSetRegistry

    public init(journal: ReplaceJournal, registry: TestSetRegistry = .init()) {
        self.journal = journal
        self.registry = registry
    }

    public convenience init() throws { self.init(journal: try ReplaceJournal(url: Self.journalURL)) }

    public func remove(_ ids: [String], bytes: [String: Int64], note: String = "marked Delete in triage") async throws -> Result {
        try resolvePending()
        var result = Result()
        let present = ids.filter { ReplaceEngine.fetch($0) != nil }
        for id in ids where !present.contains(id) { result.skipped[id] = "no longer in the library" }
        // Items the guard refuses stay; the rest go ahead.
        let allowed = TestSetGuard.allowed(present, registry: registry)
        for id in present where !allowed.contains(id) { result.skipped[id] = "outside the test albums" }
        let removeIDs = present.filter(allowed.contains)
        guard !removeIDs.isEmpty else { return result }

        // Journal first.
        let batch = "triage-" + UUID().uuidString.prefix(8)
        var items: [ReplaceJournal.Item] = []
        for id in removeIDs {
            guard let a = ReplaceEngine.fetch(id) else { continue }
            items.append(try journal.add(batch: batch, sourceID: id, preset: Self.preset,
                                         snapshot: SimilarRemover.snapshot(a, bytes: bytes[id] ?? 0), note: note))
        }

        // Guard again right before the change, then one change for everything (one system dialog).
        try TestSetGuard.check(removeIDs, registry: registry)
        for item in items { try journal.update(item.id, to: .deleteRequested) }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: removeIDs, options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch {
            for item in items { try journal.update(item.id, to: .skipped, note: "not removed: \(error.localizedDescription)") }
            result.notRemoved = error.localizedDescription
            return result
        }
        for item in items {
            if ReplaceEngine.fetch(item.sourceID) == nil {
                try journal.update(item.id, to: .done, note: "in Recently Deleted")
                result.removed.append(item.sourceID)
                result.freedBytes += bytes[item.sourceID] ?? 0
            } else {
                try journal.update(item.id, to: .skipped, note: "still in the library after deletion")
                result.skipped[item.sourceID] = "still in the library after deletion"
            }
        }
        return result
    }

    /// After a crash or quit between "delete requested" and the result: gone means done.
    public func resolvePending() throws {
        for item in try journal.unfinished() {
            let gone = ReplaceEngine.fetch(item.sourceID) == nil
            if item.state == .deleteRequested {
                try journal.update(item.id, to: gone ? .done : .skipped,
                                   note: gone ? "in Recently Deleted (found on resume)" : "not removed (found on resume)")
            } else {
                try journal.update(item.id, to: .skipped, note: "interrupted before removal; nothing deleted")
            }
        }
    }
}
