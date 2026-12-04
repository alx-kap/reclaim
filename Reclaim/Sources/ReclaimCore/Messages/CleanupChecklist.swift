import Foundation

/// M2 task 5, guided deletion. Reclaim never deletes from Messages; the user does, in Messages.
/// The checklist remembers which attachments the user meant to remove and tracks progress by
/// rescanning chat.db: an attachment whose row is gone has been deleted.
/// Stored at ~/Library/Application Support/Reclaim/checklist.json.
public struct CleanupItem: Codable, Sendable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        case inPhotos, largeVideos, older
        /// Chosen in Clean Up Messages (any mix).
        case selected
        public init(_ k: ConversationTriage.Kind) {
            switch k {
            case .inPhotos: self = .inPhotos
            case .largeVideos: self = .largeVideos
            case .older: self = .older
            }
        }
    }

    public var id: UUID
    public var chatRowID: Int64
    public var chatGUID: String
    public var kind: Kind
    /// attachment.guid → bytes when added.
    public var attachments: [String: Int64]
    public var addedAt: Date
    /// Set when the user ticks it off (or when nothing is left).
    public var doneAt: Date?

    public var plannedBytes: Int64 { attachments.values.reduce(0, +) }

    public init(id: UUID = UUID(), chatRowID: Int64, chatGUID: String, kind: Kind,
                attachments: [String: Int64], addedAt: Date = Date(), doneAt: Date? = nil) {
        self.id = id; self.chatRowID = chatRowID; self.chatGUID = chatGUID; self.kind = kind
        self.attachments = attachments; self.addedAt = addedAt; self.doneAt = doneAt
    }

    public struct Progress: Sendable, Equatable {
        public var removedCount: Int
        public var removedBytes: Int64
        public var remainingCount: Int
        public var remainingBytes: Int64
        public var fraction: Double { Double(removedBytes) / Double(max(removedBytes + remainingBytes, 1)) }
        public var isComplete: Bool { remainingCount == 0 }
    }

    /// Progress against the current scan: `present` holds the guids of attachments still in chat.db.
    public func progress(present: Set<String>) -> Progress {
        var p = Progress(removedCount: 0, removedBytes: 0, remainingCount: 0, remainingBytes: 0)
        for (guid, bytes) in attachments {
            if present.contains(guid) { p.remainingCount += 1; p.remainingBytes += bytes }
            else { p.removedCount += 1; p.removedBytes += bytes }
        }
        return p
    }

    /// Totals over several items, counting an attachment once even if it is on two items.
    public static func combined(_ items: [CleanupItem], present: Set<String>) -> Progress {
        var all: [String: Int64] = [:]
        for i in items { all.merge(i.attachments) { a, _ in a } }
        return CleanupItem(chatRowID: 0, chatGUID: "", kind: .older, attachments: all).progress(present: present)
    }

    /// The attachments a suggestion covers in one conversation (same rules as `ConversationTriage`).
    public static func attachments(for kind: Kind, chatRowID: Int64, in all: [AttachmentRecord],
                                   inPhotos: Set<Int64>, now: Date = Date(),
                                   rules: ConversationTriage.Rules = .init()) -> [AttachmentRecord] {
        let cutoff = now.addingTimeInterval(-Double(rules.olderThanDays) * 86_400)
        return all.filter { a in
            guard a.chatRowID == chatRowID else { return false }
            switch kind {
            case .inPhotos: return inPhotos.contains(a.rowID)
            case .largeVideos: return !inPhotos.contains(a.rowID) && a.kind == .video && a.bytes >= rules.largeVideoBytes
            case .older: return (a.date.map { $0 < cutoff }) ?? false
            case .selected: return false
            }
        }
    }
}

/// Loads and saves the checklist. Not thread-safe; use from one actor.
public struct CleanupStore: Sendable {
    public var url: URL
    public init(url: URL = ReclaimPaths.support.appending(path: "checklist.json")) { self.url = url }

    public func load() -> [CleanupItem] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? Self.decoder.decode([CleanupItem].self, from: data)) ?? []
    }

    public func save(_ items: [CleanupItem]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(items).write(to: url, options: .atomic)
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = .prettyPrinted; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
