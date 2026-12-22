import Foundation

/// The replace engine's action journal (ARCHITECTURE.md → Replace engine), at
/// ~/Library/Application Support/Reclaim/journal.sqlite. Every step is written here *before*
/// the change it describes, so a crash or quit can always be resumed or explained. Unlike the
/// index this is a record, not a cache: it is never dropped; schema changes must migrate.
/// Thread-safe (one lock around the connection).
public final class ReplaceJournal: @unchecked Sendable {
    public static let schemaVersion: Int64 = 1
    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "journal.sqlite") }

    public enum State: String, Sendable, CaseIterable {
        case planned, downloaded, transformed, fileVerified
        /// Written just before the new asset is created; resolved on resume by looking for it.
        case creating
        case created, assetVerified
        /// Written just before the originals are deleted; resolved on resume by checking they are gone.
        case deleteRequested
        case done, failed, skipped
        /// Undo: written just before the new item is deleted; resolved by checking it is gone.
        case reverting
        /// Undone: the new item was deleted, the original kept.
        case reverted
        /// Cancelled before anything was added to Photos; temp files deleted, original untouched.
        case cancelled

        public var isFinal: Bool {
            switch self { case .done, .failed, .skipped, .reverted, .cancelled: true; default: false }
        }
        /// Nothing has been added to Photos yet, so the item can simply be dropped.
        public var isBeforeCreate: Bool {
            switch self { case .planned, .downloaded, .transformed, .fileVerified: true; default: false }
        }
        /// The item's temp files may still be used.
        public var needsFiles: Bool { isBeforeCreate || self == .creating }
    }

    /// What the original looked like when planned: what the replacement must match.
    public struct Snapshot: Codable, Sendable, Equatable {
        public var creationDate: Date?
        public var latitude: Double?
        public var longitude: Double?
        public var altitude: Double?
        public var isFavorite: Bool
        public var albumIDs: [String]          // user albums (regular), sorted
        public var duration: Double
        public var pixelWidth: Int
        public var pixelHeight: Int
        public var originalFilename: String
        public var originalBytes: Int64

        public init(creationDate: Date?, latitude: Double?, longitude: Double?, altitude: Double?, isFavorite: Bool,
                    albumIDs: [String], duration: Double, pixelWidth: Int, pixelHeight: Int,
                    originalFilename: String, originalBytes: Int64) {
            self.creationDate = creationDate; self.latitude = latitude; self.longitude = longitude
            self.altitude = altitude; self.isFavorite = isFavorite; self.albumIDs = albumIDs.sorted()
            self.duration = duration; self.pixelWidth = pixelWidth; self.pixelHeight = pixelHeight
            self.originalFilename = originalFilename; self.originalBytes = originalBytes
        }
    }

    public struct Item: Sendable, Equatable, Identifiable {
        public var id: Int64
        public var batch: String
        public var sourceID: String
        public var preset: String
        public var state: State
        public var snapshot: Snapshot?
        public var outputBytes: Int64?
        public var newID: String?
        public var note: String?              // failure/skip reason, or a verification summary
        public var updated: Date
    }

    private let db: SQLiteDatabase
    private let lock = NSLock()

    public init(url: URL = ReplaceJournal.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try SQLiteDatabase(path: url.path, readOnly: false)
        try db.execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=FULL;")
        var version: Int64 = 0
        try db.query("PRAGMA user_version") { version = $0.int(0) }
        if version == 0 {
            try db.execute("""
                CREATE TABLE items(
                  id INTEGER PRIMARY KEY AUTOINCREMENT, batch TEXT NOT NULL, source_id TEXT NOT NULL,
                  preset TEXT NOT NULL, state TEXT NOT NULL, snapshot BLOB, output_bytes INTEGER,
                  new_id TEXT, note TEXT, updated REAL NOT NULL);
                CREATE INDEX items_batch ON items(batch);
                CREATE TABLE events(
                  id INTEGER PRIMARY KEY AUTOINCREMENT, item_id INTEGER NOT NULL, at REAL NOT NULL,
                  state TEXT NOT NULL, note TEXT);
                PRAGMA user_version = 1;
                """)
        } else if version != Self.schemaVersion {
            throw SQLiteDatabase.Error(message: "journal schema \(version) is newer than this build (\(Self.schemaVersion))")
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    /// Adds an item in `state` (planned or skipped) and returns it.
    @discardableResult
    public func add(batch: String, sourceID: String, preset: String, state: State = .planned,
                    snapshot: Snapshot?, note: String? = nil, now: Date = Date()) throws -> Item {
        try locked {
            try db.transaction {
                try db.query("INSERT INTO items(batch, source_id, preset, state, snapshot, note, updated) VALUES (?,?,?,?,?,?,?)",
                             [.text(batch), .text(sourceID), .text(preset), .text(state.rawValue),
                              snapshot.map { .blob(try! Self.encoder.encode($0)) } ?? .null, .optional(note),
                              .double(now.timeIntervalSince1970)])
                var id: Int64 = 0
                try db.query("SELECT last_insert_rowid()") { id = $0.int(0) }
                try logEvent(id, state, note, now)
                return Item(id: id, batch: batch, sourceID: sourceID, preset: preset, state: state, snapshot: snapshot,
                            outputBytes: nil, newID: nil, note: note, updated: now)
            }
        }
    }

    /// Moves an item to `state`, optionally setting fields. Appends to the event log.
    public func update(_ id: Int64, to state: State, outputBytes: Int64? = nil, newID: String? = nil,
                       note: String? = nil, now: Date = Date()) throws {
        try locked {
            try db.transaction {
                try db.query("""
                    UPDATE items SET state = ?, output_bytes = COALESCE(?, output_bytes),
                      new_id = COALESCE(?, new_id), note = ?, updated = ? WHERE id = ?
                    """, [.text(state.rawValue), .optional(outputBytes), .optional(newID), .optional(note),
                          .double(now.timeIntervalSince1970), .int(id)])
                try logEvent(id, state, note, now)
            }
        }
    }

    public func items(batch: String? = nil) throws -> [Item] {
        try locked {
            var result: [Item] = []
            let sql = "SELECT id, batch, source_id, preset, state, snapshot, output_bytes, new_id, note, updated FROM items"
                + (batch == nil ? "" : " WHERE batch = ?") + " ORDER BY id"
            try db.query(sql, batch.map { [.text($0)] } ?? []) { r in
                result.append(Item(
                    id: r.int(0), batch: r.string(1) ?? "", sourceID: r.string(2) ?? "", preset: r.string(3) ?? "",
                    state: State(rawValue: r.string(4) ?? "") ?? .failed,
                    snapshot: r.data(5).flatMap { try? Self.decoder.decode(Snapshot.self, from: $0) },
                    outputBytes: r.optionalInt(6), newID: r.string(7), note: r.string(8),
                    updated: Date(timeIntervalSince1970: r.double(9))))
            }
            return result
        }
    }

    /// Items that still need work (or a decision), oldest first.
    public func unfinished() throws -> [Item] { try items().filter { !$0.state.isFinal } }

    /// The state history of one item.
    public func events(_ id: Int64) throws -> [(State, String?)] {
        try locked {
            var result: [(State, String?)] = []
            try db.query("SELECT state, note FROM events WHERE item_id = ? ORDER BY id", [.int(id)]) {
                result.append((State(rawValue: $0.string(0) ?? "") ?? .failed, $0.string(1)))
            }
            return result
        }
    }

    private func logEvent(_ id: Int64, _ state: State, _ note: String?, _ now: Date) throws {
        try db.query("INSERT INTO events(item_id, at, state, note) VALUES (?,?,?,?)",
                     [.int(id), .double(now.timeIntervalSince1970), .text(state.rawValue), .optional(note)])
    }

    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .millisecondsSince1970; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .millisecondsSince1970; return d }()
}
