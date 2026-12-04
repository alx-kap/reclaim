import Foundation

/// SQLite cache of scan results at ~/Library/Application Support/Reclaim/index.sqlite, so the
/// app opens instantly and later milestones can query it. It is a cache: on a schema change it
/// is dropped and rebuilt by the next scan. Thread-safe (one lock around the connection).
public final class IndexStore: @unchecked Sendable {
    public static let schemaVersion: Int64 = 1
    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "index.sqlite") }

    private let db: SQLiteDatabase
    private let lock = NSLock()

    public init(url: URL = IndexStore.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try SQLiteDatabase(path: url.path, readOnly: false)
        try db.execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=OFF;")
        var version: Int64 = 0
        try db.query("PRAGMA user_version") { version = $0.int(0) }
        if version != Self.schemaVersion {
            try db.execute(Self.dropAll)
            try db.execute(Self.schema)
            try db.execute("PRAGMA user_version = \(Self.schemaVersion)")
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: Meta

    public enum MetaKey: String {
        case photosChangeToken, photosScannedAt, messagesScannedAt, messagesMaxRowID, messagesMessageCount, messagesDayCounts
    }

    public func setMeta(_ key: MetaKey, _ value: Data?) throws {
        try locked {
            if let value {
                try db.query("INSERT OR REPLACE INTO meta(key, value) VALUES (?, ?)", [.text(key.rawValue), .blob(value)])
            } else {
                try db.query("DELETE FROM meta WHERE key = ?", [.text(key.rawValue)])
            }
        }
    }

    public func meta(_ key: MetaKey) throws -> Data? {
        try locked {
            var v: Data?
            try db.query("SELECT value FROM meta WHERE key = ?", [.text(key.rawValue)]) { v = $0.data(0) }
            return v
        }
    }

    public func setMetaDate(_ key: MetaKey, _ date: Date) throws {
        try setMeta(key, withUnsafeBytes(of: date.timeIntervalSince1970.bitPattern.bigEndian) { Data($0) })
    }

    public func metaDate(_ key: MetaKey) throws -> Date? {
        guard let d = try meta(key), d.count == 8 else { return nil }
        let bits = d.reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
        return Date(timeIntervalSince1970: Double(bitPattern: bits))
    }

    // MARK: Photos

    /// Replaces the whole Photos index (after a full scan).
    public func replaceAssets(_ records: [AssetRecord]) throws {
        try locked {
            try db.transaction {
                try db.execute("DELETE FROM assets; DELETE FROM asset_resources;")
                try insertAssets(records)
            }
        }
    }

    /// Applies an incremental change set.
    public func applyAssetChanges(upserted: [AssetRecord], deleted: [String], albumCounts: [String: Int]?) throws {
        try locked {
            try db.transaction {
                let delA = try db.prepare("DELETE FROM assets WHERE local_id = ?")
                let delR = try db.prepare("DELETE FROM asset_resources WHERE local_id = ?")
                for id in deleted + upserted.map(\.localIdentifier) {
                    try delA.run([.text(id)])
                    try delR.run([.text(id)])
                }
                try insertAssets(upserted)
                if let albumCounts {
                    // Album membership can change without the asset itself changing: rewrite all counts.
                    try db.execute("UPDATE assets SET album_count = 0")
                    let upd = try db.prepare("UPDATE assets SET album_count = ? WHERE local_id = ?")
                    for (id, n) in albumCounts { try upd.run([.int(Int64(n)), .text(id)]) }
                }
            }
        }
    }

    private func insertAssets(_ records: [AssetRecord]) throws {
        let insA = try db.prepare("""
            INSERT INTO assets (local_id, media_kind, subtypes, source, burst_id, burst_sel, represents_burst,
                favorite, hidden, edited, created, w, h, duration, album_count)
            VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
            """)
        let insR = try db.prepare("""
            INSERT INTO asset_resources (local_id, kind, uti, filename, bytes, is_local) VALUES (?,?,?,?,?,?)
            """)
        for a in records {
            try insA.run([
                .text(a.localIdentifier), .int(Int64(a.mediaKind.rawValue)), .int(Int64(a.subtypes.rawValue)),
                .text(a.source.rawValue), .optional(a.burstIdentifier), .int(Int64(a.burstSelection.rawValue)),
                .bool(a.representsBurst), .bool(a.isFavorite), .bool(a.isHidden), .bool(a.hasAdjustments),
                .optional(a.creationDate?.timeIntervalSince1970), .int(Int64(a.pixelWidth)),
                .int(Int64(a.pixelHeight)), .double(a.duration), .int(Int64(a.userAlbumCount)),
            ])
            for r in a.resources {
                try insR.run([.text(a.localIdentifier), .int(Int64(r.kind.rawValue)), .text(r.uti),
                              .text(r.filename), .optional(r.bytes), .optional(r.isLocal)])
            }
        }
    }

    public func loadAssets() throws -> [AssetRecord] {
        try locked {
            var resources: [String: [ResourceRecord]] = [:]
            try db.query("SELECT local_id, kind, uti, filename, bytes, is_local FROM asset_resources ORDER BY rowid") { r in
                resources[r.string(0) ?? "", default: []].append(ResourceRecord(
                    kind: .init(rawValue: Int(r.int(1))), uti: r.string(2) ?? "", filename: r.string(3) ?? "",
                    bytes: r.optionalInt(4), isLocal: r.optionalBool(5)))
            }
            var assets: [AssetRecord] = []
            try db.query("""
                SELECT local_id, media_kind, subtypes, source, burst_id, burst_sel, represents_burst, favorite,
                       hidden, edited, created, w, h, duration, album_count FROM assets ORDER BY rowid
                """) { r in
                let id = r.string(0) ?? ""
                assets.append(AssetRecord(
                    localIdentifier: id,
                    mediaKind: .init(rawValue: Int(r.int(1))) ?? .unknown,
                    subtypes: AssetSubtypes(rawValue: UInt(r.int(2))),
                    source: .init(rawValue: r.string(3) ?? "") ?? .other,
                    burstIdentifier: r.string(4),
                    burstSelection: BurstSelection(rawValue: UInt(r.int(5))),
                    representsBurst: r.bool(6), isFavorite: r.bool(7), isHidden: r.bool(8), hasAdjustments: r.bool(9),
                    creationDate: r.optionalDouble(10).map(Date.init(timeIntervalSince1970:)),
                    pixelWidth: Int(r.int(11)), pixelHeight: Int(r.int(12)), duration: r.double(13),
                    userAlbumCount: Int(r.int(14)), resources: resources[id] ?? []))
            }
            return assets
        }
    }

    // MARK: Messages

    /// Replaces the whole Messages index. Messages is always rescanned in full (~5.5 s on the
    /// author's 41k attachments); incremental by ROWID would miss deletions, which M2 tracks.
    public func replaceMessages(conversations: [ConversationRecord], attachments: [AttachmentRecord]) throws {
        try locked {
            try db.transaction {
                try db.execute("DELETE FROM conversations; DELETE FROM attachments;")
                let insC = try db.prepare("""
                    INSERT INTO conversations (rowid, guid, identifier, display_name, is_group, participants)
                    VALUES (?,?,?,?,?,?)
                    """)
                for c in conversations {
                    let participants = String(decoding: try JSONEncoder().encode(c.participants), as: UTF8.self)
                    try insC.run([.int(c.rowID), .text(c.guid), .text(c.identifier), .optional(c.displayName),
                                  .bool(c.isGroup), .text(participants)])
                }
                let insA = try db.prepare("""
                    INSERT INTO attachments (rowid, guid, chat_rowid, sender, is_from_me, date, mime, uti,
                        transfer_name, kind, path, on_disk, reported_bytes, file_bytes, live_bytes, extra_bytes)
                    VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)
                    """)
                for a in attachments {
                    try insA.run([
                        .int(a.rowID), .text(a.guid), .optional(a.chatRowID), .optional(a.senderHandle),
                        .bool(a.isFromMe), .optional(a.date?.timeIntervalSince1970), .optional(a.mimeType),
                        .optional(a.uti), .optional(a.transferName), .text(a.kind.rawValue), .optional(a.path),
                        .bool(a.isOnDisk), .int(a.reportedBytes), .optional(a.fileBytes),
                        .int(a.livePhotoVideoBytes), .int(a.extraLocalBytes),
                    ])
                }
            }
        }
    }

    public func loadAttachments() throws -> [AttachmentRecord] {
        try locked {
            var out: [AttachmentRecord] = []
            try db.query("""
                SELECT rowid, guid, chat_rowid, sender, is_from_me, date, mime, uti, transfer_name, kind, path,
                       on_disk, reported_bytes, file_bytes, live_bytes, extra_bytes FROM attachments ORDER BY rowid
                """) { r in
                out.append(AttachmentRecord(
                    rowID: r.int(0), guid: r.string(1) ?? "", chatRowID: r.optionalInt(2), senderHandle: r.string(3),
                    isFromMe: r.bool(4), date: r.optionalDouble(5).map(Date.init(timeIntervalSince1970:)),
                    mimeType: r.string(6), uti: r.string(7), transferName: r.string(8),
                    kind: .init(rawValue: r.string(9) ?? "") ?? .other, path: r.string(10), isOnDisk: r.bool(11),
                    reportedBytes: r.int(12), fileBytes: r.optionalInt(13),
                    livePhotoVideoBytes: r.int(14), extraLocalBytes: r.int(15)))
            }
            return out
        }
    }

    /// Conversations with totals recomputed from the stored attachments (totals aren't stored).
    public func loadConversations(attachments: [AttachmentRecord]) throws -> (conversations: [ConversationRecord], unassigned: ConversationRecord.Totals) {
        var chats: [ConversationRecord] = try locked {
            var out: [ConversationRecord] = []
            try db.query("SELECT rowid, guid, identifier, display_name, is_group, participants FROM conversations ORDER BY rowid") { r in
                let participants = (try? JSONDecoder().decode([String].self, from: Data((r.string(5) ?? "[]").utf8))) ?? []
                out.append(ConversationRecord(rowID: r.int(0), guid: r.string(1) ?? "", identifier: r.string(2) ?? "",
                                              displayName: r.string(3), isGroup: r.bool(4), participants: participants))
            }
            return out
        }
        let unassigned = MessagesScanner.totals(attachments, into: &chats)
        return (chats, unassigned)
    }

    // MARK: Schema

    static let dropAll = """
        DROP TABLE IF EXISTS meta; DROP TABLE IF EXISTS assets; DROP TABLE IF EXISTS asset_resources;
        DROP TABLE IF EXISTS conversations; DROP TABLE IF EXISTS attachments;
        """

    static let schema = """
        CREATE TABLE meta (key TEXT PRIMARY KEY, value BLOB);
        CREATE TABLE assets (
            local_id TEXT PRIMARY KEY, media_kind INTEGER, subtypes INTEGER, source TEXT, burst_id TEXT,
            burst_sel INTEGER, represents_burst INTEGER, favorite INTEGER, hidden INTEGER, edited INTEGER,
            created REAL, w INTEGER, h INTEGER, duration REAL, album_count INTEGER);
        CREATE TABLE asset_resources (
            local_id TEXT NOT NULL, kind INTEGER, uti TEXT, filename TEXT, bytes INTEGER, is_local INTEGER);
        CREATE INDEX asset_resources_local_id ON asset_resources(local_id);
        CREATE TABLE conversations (
            rowid INTEGER PRIMARY KEY, guid TEXT, identifier TEXT, display_name TEXT, is_group INTEGER, participants TEXT);
        CREATE TABLE attachments (
            rowid INTEGER PRIMARY KEY, guid TEXT, chat_rowid INTEGER, sender TEXT, is_from_me INTEGER, date REAL,
            mime TEXT, uti TEXT, transfer_name TEXT, kind TEXT, path TEXT, on_disk INTEGER, reported_bytes INTEGER,
            file_bytes INTEGER, live_bytes INTEGER, extra_bytes INTEGER);
        CREATE INDEX attachments_chat ON attachments(chat_rowid);
        """
}
