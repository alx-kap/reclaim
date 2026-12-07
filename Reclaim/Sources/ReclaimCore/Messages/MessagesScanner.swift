import Foundation

/// Reads Messages attachments and conversations from a read-only snapshot of chat.db.
/// Never writes under ~/Library/Messages (CLAUDE.md). Needs Messages access (MessagesAccess).
public struct MessagesScanner: Sendable {
    public enum Event: Sendable {
        case progress(phase: Phase, done: Int, total: Int)
        case finished(Result)
    }

    public enum Phase: String, Sendable { case copying, reading, measuring }

    public struct Result: Sendable {
        public var attachments: [AttachmentRecord]
        public var conversations: [ConversationRecord]
        /// Attachments not reachable from any chat.
        public var unassigned: ConversationRecord.Totals
        /// Highest attachment ROWID seen, for incremental rescans.
        public var maxAttachmentRowID: Int64
        public var messageCount: Int
        /// Messages per day (days since 2001-01-01 UTC), for the Keep Messages calculator.
        public var messageDayCounts: [Int: Int] = [:]
        public var duration: Duration
    }

    public enum ScanError: Error, Equatable { case noMessagesAccess, noMessagesDatabase }

    public var databaseURL: URL
    /// Used to expand `~/` in `attachment.filename`.
    public var homeDirectory: String

    public init(databaseURL: URL = ChatDBSnapshot.liveDatabaseURL,
                homeDirectory: String = FileManager.default.homeDirectoryForCurrentUser.path) {
        self.databaseURL = databaseURL
        self.homeDirectory = homeDirectory
    }

    public func scan() -> AsyncThrowingStream<Event, Error> {
        let scanner = self
        return AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .utility) {
                do {
                    let result = try scanner.run { continuation.yield($0) }
                    continuation.yield(.finished(result))
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Synchronous scan; `emit` gets progress events. Throws CancellationError when cancelled.
    public func run(emit: (Event) -> Void = { _ in }) throws -> Result {
        let clock = ContinuousClock()
        let start = clock.now
        switch MessagesAccess.databaseStatus(path: databaseURL.path) {
        case .readable: break
        case .denied: throw ScanError.noMessagesAccess
        case .missing: throw ScanError.noMessagesDatabase
        case .failed(let e): throw SQLiteDatabase.Error(message: e)
        }

        emit(.progress(phase: .copying, done: 0, total: 1))
        let snapshot = try ChatDBSnapshot.make(from: databaseURL)
        defer { snapshot.remove() }
        let db = try snapshot.open()
        try Task.checkCancellation()

        emit(.progress(phase: .reading, done: 0, total: 1))
        var messageCount = 0
        try db.query("SELECT COUNT(*) FROM message") { messageCount = Int($0.int(0)) }
        var dayCounts: [Int: Int] = [:]
        try db.query("SELECT date FROM message") { row in
            if let d = row.optionalInt(0).flatMap(AppleDate.date(fromChatDB:)) { dayCounts[KeepMessages.day(d), default: 0] += 1 }
        }
        var conversations = try readChats(db)
        var rows = try readAttachmentRows(db)
        try Task.checkCancellation()

        emit(.progress(phase: .measuring, done: 0, total: rows.count))
        var paths: [Int64: String] = [:]
        for r in rows { if let p = r.path { paths[r.rowID] = p } }
        let sizes = AttachmentSizer.measure(paths)
        for i in rows.indices {
            if let s = sizes[rows[i].rowID] {
                rows[i].fileBytes = s.fileBytes
                rows[i].isOnDisk = s.fileBytes != nil
                // Only an image's .mov is its Live Photo video; next to videos it's a copy.
                if rows[i].kind == .image {
                    rows[i].livePhotoVideoBytes = s.largestMovieBytes
                    rows[i].extraLocalBytes = s.otherBytes
                } else {
                    rows[i].extraLocalBytes = s.largestMovieBytes + s.otherBytes
                }
            }
        }
        emit(.progress(phase: .measuring, done: rows.count, total: rows.count))

        let unassigned = Self.totals(rows, into: &conversations)
        return Result(attachments: rows, conversations: conversations, unassigned: unassigned,
                      maxAttachmentRowID: rows.map(\.rowID).max() ?? 0,
                      messageCount: messageCount, messageDayCounts: dayCounts, duration: clock.now - start)
    }

    /// Adds every attachment to its conversation's totals. Returns the totals of attachments
    /// that belong to no chat.
    public static func totals(_ attachments: [AttachmentRecord],
                              into conversations: inout [ConversationRecord]) -> ConversationRecord.Totals {
        var index: [Int64: Int] = [:]
        for (i, c) in conversations.enumerated() { index[c.rowID] = i }
        var unassigned = ConversationRecord.Totals()
        for a in attachments {
            if let chat = a.chatRowID, let i = index[chat] {
                conversations[i].totals.add(a)
            } else {
                unassigned.add(a)
            }
        }
        return unassigned
    }

    func readChats(_ db: SQLiteDatabase) throws -> [ConversationRecord] {
        var participants: [Int64: [String]] = [:]
        try db.query("""
            SELECT chj.chat_id, h.id FROM chat_handle_join chj
            JOIN handle h ON h.ROWID = chj.handle_id ORDER BY chj.chat_id, h.ROWID
            """) { row in
            if let id = row.string(1) { participants[row.int(0), default: []].append(id) }
        }
        var chats: [ConversationRecord] = []
        try db.query("SELECT ROWID, guid, chat_identifier, display_name, style FROM chat") { row in
            let name = row.string(3).flatMap { $0.isEmpty ? nil : $0 }
            chats.append(ConversationRecord(
                rowID: row.int(0), guid: row.string(1) ?? "", identifier: row.string(2) ?? "",
                displayName: name, isGroup: ConversationRecord.isGroup(style: row.int(4)),
                participants: participants[row.int(0)] ?? []))
        }
        return chats
    }

    /// One row per attachment. An attachment in several chats (rare) goes to the lowest chat ROWID.
    func readAttachmentRows(_ db: SQLiteDatabase, afterRowID: Int64 = 0) throws -> [AttachmentRecord] {
        var rows: [AttachmentRecord] = []
        try db.query("""
            SELECT a.ROWID, a.guid, a.filename, a.mime_type, a.uti, a.transfer_name,
                   COALESCE(a.total_bytes, 0), COALESCE(a.is_sticker, 0), COALESCE(a.hide_attachment, 0),
                   a.created_date, COALESCE(m.is_from_me, a.is_outgoing, 0), h.id, m.date, MIN(cmj.chat_id)
            FROM attachment a
            LEFT JOIN message_attachment_join maj ON maj.attachment_id = a.ROWID
            LEFT JOIN message m ON m.ROWID = maj.message_id
            LEFT JOIN handle h ON h.ROWID = m.handle_id
            LEFT JOIN chat_message_join cmj ON cmj.message_id = m.ROWID
            WHERE a.ROWID > ?
            GROUP BY a.ROWID
            ORDER BY a.ROWID
            """, [.int(afterRowID)]) { row in
            if rows.count % 5000 == 0 { try Task.checkCancellation() }
            let isFromMe = row.int(10) != 0
            let messageDate = row.optionalInt(12).flatMap(AppleDate.date(fromChatDB:))
            rows.append(AttachmentRecord(
                rowID: row.int(0),
                guid: row.string(1) ?? "",
                chatRowID: row.optionalInt(13),
                senderHandle: isFromMe ? nil : row.string(11),
                isFromMe: isFromMe,
                date: messageDate ?? row.optionalInt(9).flatMap(AppleDate.date(fromChatDB:)),
                mimeType: row.string(3),
                uti: row.string(4),
                transferName: row.string(5),
                kind: AttachmentRecord.kind(mimeType: row.string(3), uti: row.string(4),
                                            isSticker: row.int(7) != 0, isHidden: row.int(8) != 0),
                path: expand(row.string(2)),
                isOnDisk: false,
                reportedBytes: row.int(6),
                fileBytes: nil))
        }
        return rows
    }

    func expand(_ filename: String?) -> String? {
        guard let f = filename, !f.isEmpty else { return nil }
        if f == "~" { return homeDirectory }
        if f.hasPrefix("~/") { return homeDirectory + f.dropFirst() }
        return f
    }
}
