import Foundation

/// The person's decisions on the Similar Photos screen: which members of a group they keep,
/// and whether they've confirmed the group. Reclaim's pick is only a suggestion; this is the
/// final say. Stored at ~/Library/Application Support/Reclaim/similar-review.json.
public struct SimilarReview: Codable, Sendable, Equatable {
    public struct Decision: Codable, Sendable, Equatable {
        /// The group's members when the decision was made; a group whose members changed
        /// (new shots, deletions) starts over.
        public var members: [String]
        /// What Reclaim suggested keeping, for the agreement count.
        public var suggested: Set<String>
        /// What the person keeps. Never empty.
        public var keep: Set<String>
        /// Confirmed: the group's other members are ready to be removed.
        public var isConfirmed: Bool
        public var decidedAt: Date

        public init(members: [String], suggested: Set<String>, keep: Set<String>, isConfirmed: Bool, decidedAt: Date = Date()) {
            self.members = members
            self.suggested = suggested
            self.keep = keep
            self.isConfirmed = isConfirmed
            self.decidedAt = decidedAt
        }

        /// Members to remove (everything not kept).
        public var remove: [String] { members.filter { !keep.contains($0) } }
    }

    /// By group id.
    public var decisions: [String: Decision] = [:]

    public init(decisions: [String: Decision] = [:]) { self.decisions = decisions }

    /// The decision for `group`, if it still applies to the same members.
    public func decision(for group: ScoredGroup) -> Decision? {
        guard let d = decisions[group.id], d.members == group.group.assetIDs else { return nil }
        return d
    }

    /// What's kept now: the person's choice, else Reclaim's suggestion.
    public func keep(for group: ScoredGroup) -> Set<String> {
        decision(for: group)?.keep ?? Set(group.keepers.map(\.assetID))
    }

    public func isConfirmed(_ group: ScoredGroup) -> Bool { decision(for: group)?.isConfirmed ?? false }

    /// Toggles one member. The last kept member can't be removed (a group always keeps one).
    /// Returns false when nothing changed.
    @discardableResult
    public mutating func toggle(_ id: String, in group: ScoredGroup) -> Bool {
        guard group.group.assetIDs.contains(id) else { return false }
        var keep = self.keep(for: group)
        if keep.contains(id) {
            guard keep.count > 1 else { return false }
            keep.remove(id)
        } else {
            keep.insert(id)
        }
        set(keep, confirmed: isConfirmed(group), in: group)
        return true
    }

    public mutating func confirm(_ group: ScoredGroup) { set(keep(for: group), confirmed: true, in: group) }

    /// Keep every member and confirm: nothing will be removed from this group.
    public mutating func keepAll(_ group: ScoredGroup) { set(Set(group.group.assetIDs), confirmed: true, in: group) }

    /// Back to "to review", keeping the marks.
    public mutating func reopen(_ group: ScoredGroup) { set(keep(for: group), confirmed: false, in: group) }

    /// Forget the person's marks and go back to Reclaim's suggestion.
    public mutating func reset(_ group: ScoredGroup) { decisions[group.id] = nil }

    mutating func set(_ keep: Set<String>, confirmed: Bool, in group: ScoredGroup) {
        decisions[group.id] = Decision(members: group.group.assetIDs, suggested: Set(group.keepers.map(\.assetID)),
                                       keep: keep, isConfirmed: confirmed)
    }

    /// Confirmed groups where the person kept exactly what Reclaim suggested (the M4 target is
    /// ≥ 80% on 50 groups). Groups kept whole don't count: they say nothing about the pick.
    public func agreement(in groups: [ScoredGroup]) -> (agreed: Int, total: Int) {
        var agreed = 0, total = 0
        for g in groups {
            guard let d = decision(for: g), d.isConfirmed, d.keep.count < d.members.count else { continue }
            total += 1
            if d.keep == d.suggested { agreed += 1 }
        }
        return (agreed, total)
    }

    // MARK: Storage

    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "similar-review.json") }

    public static func load(_ url: URL = defaultURL) -> SimilarReview {
        guard let d = try? Data(contentsOf: url) else { return SimilarReview() }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(SimilarReview.self, from: d)) ?? SimilarReview()
    }

    public func save(_ url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
