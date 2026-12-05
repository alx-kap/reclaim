import Foundation

/// M2 task 1: per conversation, what could be removed in Messages and how much it frees.
/// Pure: built from scan records and "Already in Photos" matches. Suggestions overlap (one
/// attachment can be old *and* a large video), so they are never added up — except
/// `canFree`, which is defined on disjoint sets (in Photos ∪ large videos not in Photos).
public struct ConversationTriage: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        /// Already in the Photos library: removing the Messages copy loses nothing.
        case inPhotos
        /// Videos ≥ 10 MB that aren't in Photos: save them first if you want to keep them.
        case largeVideos
        /// Every attachment older than the cutoff.
        case older
    }

    public struct Suggestion: Sendable, Hashable {
        public var kind: Kind
        public var count: Int
        public var bytes: Int64
    }

    public var chatRowID: Int64
    public var totalBytes: Int64
    /// In Photos + large videos not in Photos.
    public var canFree: Int64
    /// Bytes of attachments not on this Mac (can't be checked against Photos).
    public var notOnMacBytes: Int64
    /// Non-empty suggestions, largest first.
    public var suggestions: [Suggestion]

    public var id: Int64 { chatRowID }

    public struct Rules: Sendable {
        public var largeVideoBytes: Int64 = 10_000_000
        public var olderThanDays = 365
        public init() {}
    }

    /// One triage per conversation that has attachments, ranked by `canFree`, then size.
    public static func make(attachments: [AttachmentRecord], inPhotos: Set<Int64>, now: Date = Date(),
                            rules: Rules = .init()) -> [ConversationTriage] {
        let cutoff = now.addingTimeInterval(-Double(rules.olderThanDays) * 86_400)
        var byChat: [Int64: ConversationTriage] = [:]
        var sugg: [Int64: [Kind: Suggestion]] = [:]
        for a in attachments {
            guard let chat = a.chatRowID else { continue }
            var t = byChat[chat] ?? ConversationTriage(chatRowID: chat, totalBytes: 0, canFree: 0, notOnMacBytes: 0, suggestions: [])
            t.totalBytes += a.bytes
            if !a.isOnDisk { t.notOnMacBytes += a.bytes }
            func add(_ k: Kind) {
                sugg[chat, default: [:]][k, default: Suggestion(kind: k, count: 0, bytes: 0)].count += 1
                sugg[chat, default: [:]][k, default: Suggestion(kind: k, count: 0, bytes: 0)].bytes += a.bytes
            }
            if inPhotos.contains(a.rowID) {
                add(.inPhotos); t.canFree += a.bytes
            } else if a.kind == .video, a.bytes >= rules.largeVideoBytes {
                add(.largeVideos); t.canFree += a.bytes
            }
            if let d = a.date, d < cutoff { add(.older) }
            byChat[chat] = t
        }
        return byChat.values.map { t in
            var t = t
            let order = Kind.allCases
            t.suggestions = (sugg[t.chatRowID] ?? [:]).values.sorted {
                ($0.bytes, -order.firstIndex(of: $0.kind)!) > ($1.bytes, -order.firstIndex(of: $1.kind)!)
            }
            return t
        }
        .sorted { ($0.canFree, $0.totalBytes, $0.chatRowID) > ($1.canFree, $1.totalBytes, $1.chatRowID) }
    }
}
