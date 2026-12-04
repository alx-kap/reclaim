import Foundation

/// What "Clean Up Messages" offers to remove: per conversation, the photos and videos already
/// in Photos (selected by default) and large videos that aren't (not selected; saved first if
/// chosen). Texts are never part of it. Pure.
public struct CleanupPlan: Sendable {
    public struct Entry: Sendable, Identifiable, Hashable {
        public var attachment: AttachmentRecord
        public var inPhotos: Bool
        public var id: String { attachment.guid }
    }

    public struct Group: Sendable, Identifiable {
        public var chatRowID: Int64
        public var entries: [Entry]               // largest first
        public var id: Int64 { chatRowID }
        public var bytes: Int64 { entries.reduce(0) { $0 + $1.attachment.bytes } }
    }

    public var groups: [Group]                    // largest first

    public var inPhotos: (count: Int, bytes: Int64) { sum { $0.inPhotos } }
    public var notInPhotos: (count: Int, bytes: Int64) { sum { !$0.inPhotos } }

    private func sum(_ f: (Entry) -> Bool) -> (count: Int, bytes: Int64) {
        var r = (count: 0, bytes: Int64(0))
        for g in groups { for e in g.entries where f(e) { r.count += 1; r.bytes += e.attachment.bytes } }
        return r
    }

    /// Default selection: everything already in Photos.
    public var defaultSelection: Set<String> {
        Set(groups.flatMap { $0.entries.filter(\.inPhotos).map(\.id) })
    }

    public static func make(attachments: [AttachmentRecord], inPhotos: Set<Int64>,
                            largeVideoBytes: Int64 = 10_000_000) -> CleanupPlan {
        var byChat: [Int64: [Entry]] = [:]
        for a in attachments {
            guard let chat = a.chatRowID else { continue }
            let matched = inPhotos.contains(a.rowID)
            // Only items on this Mac can be checked or saved; large videos elsewhere are left out.
            guard matched || (a.kind == .video && a.bytes >= largeVideoBytes && a.isOnDisk) else { continue }
            byChat[chat, default: []].append(Entry(attachment: a, inPhotos: matched))
        }
        let groups = byChat.map { Group(chatRowID: $0.key, entries: $0.value.sorted { $0.attachment.bytes > $1.attachment.bytes }) }
            .sorted { ($0.bytes, $0.chatRowID) > ($1.bytes, $1.chatRowID) }
        return CleanupPlan(groups: groups)
    }
}
