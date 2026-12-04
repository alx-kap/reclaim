import Foundation

/// Cache for "Already in Photos": file facts and pixel signatures of attachments, and pixel
/// signatures of Photos items, at ~/Library/Caches/Reclaim/matches.sqlite. Each row carries a
/// key describing the item it was made from; a changed item gets a new key and is recomputed.
/// Pure cache: dropped on a schema change. Thread-safe.
public final class MatchStore: @unchecked Sendable {
    public static let schemaVersion: Int64 = 2
    public static var defaultURL: URL { ReclaimPaths.caches.appending(path: "matches.sqlite") }

    private let db: SQLiteDatabase
    private let lock = NSLock()

    public init(url: URL = MatchStore.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try SQLiteDatabase(path: url.path, readOnly: false)
        try db.execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
        var version: Int64 = 0
        try db.query("PRAGMA user_version") { version = $0.int(0) }
        if version != Self.schemaVersion {
            try db.execute("""
                DROP TABLE IF EXISTS attachments; DROP TABLE IF EXISTS assets; DROP TABLE IF EXISTS fine;
                CREATE TABLE attachments (guid TEXT PRIMARY KEY, key TEXT NOT NULL, facts BLOB, sig BLOB);
                CREATE TABLE assets (id TEXT PRIMARY KEY, key TEXT NOT NULL, sig BLOB, frame_sig BLOB);
                CREATE TABLE fine (pair TEXT PRIMARY KEY, value REAL NOT NULL);
                PRAGMA user_version = \(Self.schemaVersion);
                """)
        }
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    public struct AttachmentEntry: Sendable {
        public var facts: AttachmentFacts?
        public var signature: PixelSignature?
    }

    public struct AssetEntry: Sendable {
        /// Signature of the Photos render (poster frame for videos).
        public var signature: PixelSignature?
        /// Videos only: first frame of the original, when it was on this Mac.
        public var frameSignature: PixelSignature?
    }

    public func attachments() throws -> [String: (key: String, entry: AttachmentEntry)] {
        try locked {
            var out: [String: (String, AttachmentEntry)] = [:]
            try db.query("SELECT guid, key, facts, sig FROM attachments") { r in
                out[r.string(0) ?? ""] = (r.string(1) ?? "", AttachmentEntry(
                    facts: r.data(2).flatMap { try? Self.decoder.decode(AttachmentFacts.self, from: $0) },
                    signature: r.data(3).flatMap { try? Self.decoder.decode(PixelSignature.self, from: $0) }))
            }
            return out.mapValues { (key: $0.0, entry: $0.1) }
        }
    }

    public func assets() throws -> [String: (key: String, entry: AssetEntry)] {
        try locked {
            var out: [String: (String, AssetEntry)] = [:]
            try db.query("SELECT id, key, sig, frame_sig FROM assets") { r in
                out[r.string(0) ?? ""] = (r.string(1) ?? "", AssetEntry(
                    signature: r.data(2).flatMap { try? Self.decoder.decode(PixelSignature.self, from: $0) },
                    frameSignature: r.data(3).flatMap { try? Self.decoder.decode(PixelSignature.self, from: $0) }))
            }
            return out.mapValues { (key: $0.0, entry: $0.1) }
        }
    }

    public func save(attachment guid: String, key: String, _ e: AttachmentEntry) throws {
        try locked {
            try db.query("INSERT OR REPLACE INTO attachments(guid, key, facts, sig) VALUES (?,?,?,?)",
                         [.text(guid), .text(key), Self.blob(e.facts), Self.blob(e.signature)])
        }
    }

    public func save(asset id: String, key: String, _ e: AssetEntry) throws {
        try locked {
            try db.query("INSERT OR REPLACE INTO assets(id, key, sig, frame_sig) VALUES (?,?,?,?)",
                         [.text(id), .text(key), Self.blob(e.signature), Self.blob(e.frameSignature)])
        }
    }

    /// 128 px correlations, keyed by both items' keys (so a change to either recomputes).
    public func fineCorrelations() throws -> [String: Double] {
        try locked {
            var out: [String: Double] = [:]
            try db.query("SELECT pair, value FROM fine") { out[$0.string(0) ?? ""] = $0.double(1) }
            return out
        }
    }

    public func save(fine pair: String, _ value: Double) throws {
        try locked { try db.query("INSERT OR REPLACE INTO fine(pair, value) VALUES (?,?)", [.text(pair), .double(value)]) }
    }

    static func blob<T: Encodable>(_ v: T?) -> SQLiteDatabase.Value {
        v.flatMap { try? encoder.encode($0) }.map(SQLiteDatabase.Value.blob) ?? .null
    }

    static let encoder: PropertyListEncoder = { let e = PropertyListEncoder(); e.outputFormat = .binary; return e }()
    static let decoder = PropertyListDecoder()
}
