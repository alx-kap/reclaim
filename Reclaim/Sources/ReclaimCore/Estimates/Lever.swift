import Foundation

/// One way to get iCloud space back, with a conservative estimate and the formula behind it,
/// shown in the Overview (PLAN.md → M1 task 4).
public struct Lever: Sendable, Hashable, Identifiable {
    public enum ID: String, Sendable, CaseIterable {
        case reencodeVideos, livePhotoVideos, burstFrames, rawToHEIC, jpegToHEIC, screenshots,
             messagesVideos, messagesOldAttachments
    }

    /// Non-destructive levers keep every item (replace = create → verify → delete original);
    /// deletion levers are candidates the user reviews, never pre-selected.
    public enum Kind: String, Sendable { case nonDestructive, deletionCandidates }

    public var id: ID
    public var kind: Kind
    public var title: String
    /// Milestone that delivers the feature (e.g. "M3").
    public var milestone: String
    public var estimatedBytes: Int64
    /// Bytes of the items the estimate is based on (before saving).
    public var candidateBytes: Int64
    public var candidateCount: Int
    /// The formula, in words, for the UI.
    public var formula: String
    /// Items left out and why, e.g. ["edited": (12, 3 GB)].
    public var excluded: [String: Excluded]

    /// Only possible with Messages' own "Keep messages" setting, which deletes texts too.
    public var deletesTexts: Bool { id == .messagesOldAttachments }

    public struct Excluded: Sendable, Hashable {
        public var count: Int
        public var bytes: Int64
        public init(count: Int = 0, bytes: Int64 = 0) { self.count = count; self.bytes = bytes }
        mutating func add(_ b: Int64) { count += 1; bytes += b }
    }
}
