import Foundation
import Photos

/// What removing a confirmed group means, worked out before anything changes (pure).
public enum SimilarRemoval {
    public struct Group: Sendable, Equatable {
        public var groupID: String
        /// Kept members, in the group's order. Never empty.
        public var keep: [String]
        public var remove: [String]
        public init(groupID: String, keep: [String], remove: [String]) {
            self.groupID = groupID; self.keep = keep; self.remove = remove
        }
    }

    /// One group's change: the removed members go; the first kept member takes over their
    /// favorite flag and album memberships, so nothing the person organised is lost.
    public struct Step: Sendable, Equatable {
        public var groupID: String
        public var keeper: String
        public var remove: [String]
        public var makeFavorite: Bool
        public var addAlbums: [String]
        public var changesKeeper: Bool { makeFavorite || !addAlbums.isEmpty }
    }

    /// Reclaim's own test albums are scaffolding: never carried to a kept photo.
    public static func plan(_ groups: [Group], isFavorite: (String) -> Bool, albums: (String) -> Set<String>,
                            scaffolding: Set<String> = []) -> [Step] {
        groups.compactMap { g in
            guard let keeper = g.keep.first, !g.remove.isEmpty else { return nil }
            let removedAlbums = g.remove.reduce(into: Set<String>()) { $0.formUnion(albums($1)) }
            let keptAlbums = g.keep.reduce(into: Set<String>()) { $0.formUnion(albums($1)) }
            return Step(groupID: g.groupID, keeper: keeper, remove: g.remove,
                        makeFavorite: g.remove.contains(where: isFavorite) && !g.keep.contains(where: isFavorite),
                        addAlbums: removedAlbums.subtracting(keptAlbums).subtracting(scaffolding).sorted())
        }
    }
}

/// Removes the photos (or video copies) the person confirmed on the Similar Photos screen
/// (M4 step 5). Same rules as the video engine (CLAUDE.md → Safety rules): `TestSetGuard`
/// before every change, journaled first, the kept photo checked before anything goes, one
/// system-confirmed deletion into Recently Deleted. Its journal is separate from the video
/// engine's (similar-journal.sqlite), so neither resumes the other's work.
public final class SimilarRemover: @unchecked Sendable {
    public static var journalURL: URL { ReclaimPaths.support.appending(path: "similar-journal.sqlite") }
    static let preset = "remove-similar"

    public struct Result: Sendable, Equatable {
        public var removed: [String] = []
        public var freedBytes: Int64 = 0
        /// Removal didn't happen (Photos' dialog cancelled, or an error); nothing was deleted.
        public var notRemoved: String?
        /// Groups left out, with why (kept photo missing, carry-over failed).
        public var skipped: [String: String] = [:]
    }

    public let journal: ReplaceJournal
    let registry: TestSetRegistry

    public init(journal: ReplaceJournal, registry: TestSetRegistry = .init()) {
        self.journal = journal
        self.registry = registry
    }

    public convenience init() throws { self.init(journal: try ReplaceJournal(url: Self.journalURL)) }

    public func remove(_ groups: [SimilarRemoval.Group], bytes: [String: Int64]) async throws -> Result {
        try resolvePending()
        var result = Result()

        // Only what still exists; a group whose kept photo is gone is left alone.
        var live: [SimilarRemoval.Group] = []
        for g in groups {
            guard g.keep.allSatisfy({ Self.fetch($0) != nil }) else { result.skipped[g.groupID] = "the photo to keep is no longer in the library"; continue }
            let remove = g.remove.filter { Self.fetch($0) != nil }
            if !remove.isEmpty { live.append(.init(groupID: g.groupID, keep: g.keep, remove: remove)) }
        }
        let scaffolding = Set(TestSetGuard.scaffoldingAlbums.map(\.localIdentifier))
        var steps = SimilarRemoval.plan(live, isFavorite: { Self.fetch($0)?.isFavorite ?? false },
                                        albums: { id in Self.fetch(id).map { Set(ReplaceEngine.userAlbumIDs($0)) } ?? [] },
                                        scaffolding: scaffolding)
        // The guard covers everything this changes: removed items, and kept photos that gain a
        // favorite flag or albums. A group that fails is left alone; the rest go ahead.
        steps = steps.filter { s in
            do {
                try TestSetGuard.check(s.remove + (s.changesKeeper ? [s.keeper] : []), registry: registry)
                return true
            } catch {
                result.skipped[s.groupID] = "\(error)"
                return false
            }
        }
        guard !steps.isEmpty else { return result }

        // Journal first.
        let batch = "similar-" + UUID().uuidString.prefix(8)
        var itemsByGroup: [String: [ReplaceJournal.Item]] = [:]
        for s in steps {
            for id in s.remove {
                guard let a = Self.fetch(id) else { continue }
                let item = try journal.add(batch: batch, sourceID: id, preset: Self.preset, snapshot: Self.snapshot(a, bytes: bytes[id] ?? 0),
                                           note: "group \(s.groupID); keep \(s.keeper)")
                itemsByGroup[s.groupID, default: []].append(item)
            }
        }

        // Carry favorites and albums to the kept photo, and check it took.
        let carrying = steps.filter(\.changesKeeper)
        if !carrying.isEmpty {
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    for s in carrying {
                        guard let keeper = Self.fetch(s.keeper) else { continue }
                        if s.makeFavorite { PHAssetChangeRequest(for: keeper).isFavorite = true }
                        let albums = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: s.addAlbums, options: nil)
                        albums.enumerateObjects { c, _, _ in PHAssetCollectionChangeRequest(for: c)?.addAssets([keeper] as NSArray) }
                    }
                }
            } catch {
                for s in carrying { try skip(s, itemsByGroup, "couldn't update the photo to keep: \(error.localizedDescription)", into: &result) }
                steps.removeAll(where: \.changesKeeper)
            }
            for s in steps where s.changesKeeper {
                guard let keeper = Self.fetch(s.keeper) else { try skip(s, itemsByGroup, "the photo to keep disappeared", into: &result); continue }
                let albums = Set(ReplaceEngine.userAlbumIDs(keeper))
                if (s.makeFavorite && !keeper.isFavorite) || !Set(s.addAlbums).isSubset(of: albums) {
                    try skip(s, itemsByGroup, "the photo to keep didn't take over the favorite or albums", into: &result)
                }
            }
            steps.removeAll { result.skipped[$0.groupID] != nil }
        }
        for s in steps {
            for item in itemsByGroup[s.groupID] ?? [] {
                try journal.update(item.id, to: .assetVerified, newID: s.keeper,
                                   note: "keep \(s.keeper)" + (s.makeFavorite ? "; favorite carried" : "") + (s.addAlbums.isEmpty ? "" : "; \(s.addAlbums.count) album(s) carried"))
            }
        }

        // Delete: guard again right before, then one change for everything (one system dialog).
        let removeIDs = steps.flatMap(\.remove)
        guard !removeIDs.isEmpty else { return result }
        try TestSetGuard.check(removeIDs, registry: registry)
        let items = steps.flatMap { itemsByGroup[$0.groupID] ?? [] }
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
            if Self.fetch(item.sourceID) == nil {
                try journal.update(item.id, to: .done, note: "in Recently Deleted")
                result.removed.append(item.sourceID)
                result.freedBytes += bytes[item.sourceID] ?? 0
            } else {
                try journal.update(item.id, to: .skipped, note: "still in the library after deletion")
            }
        }
        return result
    }

    /// After a crash or quit between "delete requested" and the result: gone means done.
    public func resolvePending() throws {
        for item in try journal.unfinished() {
            switch item.state {
            case .deleteRequested:
                try journal.update(item.id, to: Self.fetch(item.sourceID) == nil ? .done : .skipped,
                                   note: Self.fetch(item.sourceID) == nil ? "in Recently Deleted (found on resume)" : "not removed (found on resume)")
            default:
                try journal.update(item.id, to: .skipped, note: "interrupted before removal; nothing deleted")
            }
        }
    }

    private func skip(_ s: SimilarRemoval.Step, _ items: [String: [ReplaceJournal.Item]], _ why: String, into result: inout Result) throws {
        for item in items[s.groupID] ?? [] { try journal.update(item.id, to: .skipped, note: why) }
        result.skipped[s.groupID] = why
    }

    static func fetch(_ id: String) -> PHAsset? { ReplaceEngine.fetch(id) }

    static func snapshot(_ a: PHAsset, bytes: Int64) -> ReplaceJournal.Snapshot {
        let primary = PHAssetResource.assetResources(for: a).first { $0.type == .photo || $0.type == .video }
        return .init(creationDate: a.creationDate, latitude: a.location?.coordinate.latitude,
                     longitude: a.location?.coordinate.longitude, altitude: a.location?.altitude,
                     isFavorite: a.isFavorite, albumIDs: ReplaceEngine.userAlbumIDs(a), duration: a.duration,
                     pixelWidth: a.pixelWidth, pixelHeight: a.pixelHeight,
                     originalFilename: primary?.originalFilename ?? "photo", originalBytes: bytes)
    }
}
