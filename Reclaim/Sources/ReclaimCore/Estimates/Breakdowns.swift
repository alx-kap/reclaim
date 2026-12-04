import Foundation

/// Count + bytes.
public struct Tally: Sendable, Hashable {
    public var count = 0
    public var bytes: Int64 = 0
    public init(count: Int = 0, bytes: Int64 = 0) { self.count = count; self.bytes = bytes }
    public mutating func add(_ b: Int64) { count += 1; bytes += b }
    var text: String { "\(count) items, \(ByteFormat.string(bytes))" }
}

/// Photos library by category and year, for the Photos tab. Categories don't overlap: each
/// asset goes to the first one that matches, in `Category.allCases` order.
public struct PhotosBreakdown: Sendable {
    public enum Category: String, Sendable, CaseIterable {
        case sloMo = "Slo-mo", cinematic = "Cinematic", spatial = "Spatial",
             screenRecordings = "Screen recordings", videos = "Videos",
             screenshots = "Screenshots", raw = "RAW", burstFrames = "Unpicked burst frames",
             livePhotos = "Live Photos", photos = "Photos", other = "Other"
    }

    public var byCategory: [Category: Tally] = [:]
    /// Year of creation → bytes, own library only. Year 0 = no date.
    public var byYear: [Int: Tally] = [:]
    public var total = Tally()
    public var sharedAlbums = Tally()
    public var unknownSizeResources = 0
    /// Bytes of the own library whose files are on this Mac (the rest is iCloud-only).
    public var localBytes: Int64 = 0
    /// Largest assets of the own library, by known bytes.
    public var largest: [AssetRecord] = []

    public init(assets: [AssetRecord], largestCount: Int = 200, calendar: Calendar = .current) {
        var own: [AssetRecord] = []
        for a in assets {
            guard a.source == .userLibrary else { sharedAlbums.add(a.knownBytes); continue }
            own.append(a)
            let b = a.knownBytes
            total.add(b)
            unknownSizeResources += a.unknownSizeCount
            localBytes += a.localBytes
            byCategory[Self.category(of: a), default: Tally()].add(b)
            let year = a.creationDate.map { calendar.component(.year, from: $0) } ?? 0
            byYear[year, default: Tally()].add(b)
        }
        largest = Array(own.sorted { $0.knownBytes > $1.knownBytes }.prefix(largestCount))
    }

    public static func category(of a: AssetRecord) -> Category {
        switch a.mediaKind {
        case .video:
            if a.subtypes.contains(.highFrameRate) { return .sloMo }
            if a.subtypes.contains(.cinematic) { return .cinematic }
            if a.subtypes.contains(.spatial) { return .spatial }
            if a.subtypes.contains(.screenRecording) { return .screenRecordings }
            return .videos
        case .image:
            if a.subtypes.contains(.spatial) { return .spatial }
            if a.subtypes.contains(.screenshot) { return .screenshots }
            if a.resources.contains(where: { ($0.kind == .photo || $0.kind == .alternatePhoto) && SavingsEstimator.isRAW($0.uti) }) { return .raw }
            if a.burstIdentifier != nil && a.burstSelection.isEmpty && !a.representsBurst { return .burstFrames }
            if a.subtypes.contains(.live) { return .livePhotos }
            return .photos
        default:
            return .other
        }
    }
}

/// Messages attachments by kind, year and conversation, for the Messages tab.
public struct MessagesBreakdown: Sendable {
    public var byKind: [AttachmentRecord.Kind: Tally] = [:]
    public var byYear: [Int: Tally] = [:]
    public var total = Tally()
    public var onThisMac = Tally()
    /// Conversations with attachments, largest first.
    public var conversations: [ConversationRecord]

    public init(attachments: [AttachmentRecord], conversations: [ConversationRecord], calendar: Calendar = .current) {
        for a in attachments {
            total.add(a.bytes)
            if a.isOnDisk { onThisMac.add(a.bytes) }
            byKind[a.kind, default: Tally()].add(a.bytes)
            let year = a.date.map { calendar.component(.year, from: $0) } ?? 0
            byYear[year, default: Tally()].add(a.bytes)
        }
        self.conversations = conversations.filter { $0.totals.count > 0 }.sorted { $0.totals.bytes > $1.totals.bytes }
    }
}
