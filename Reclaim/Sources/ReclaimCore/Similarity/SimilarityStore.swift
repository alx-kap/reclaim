import Foundation
import Vision

/// Cache for M4 grouping at ~/Library/Caches/Reclaim/similarity.sqlite: per Photos item its
/// Vision feature print, its pixel signature (poster frame for videos) and, for videos, the
/// signature of a frame from the middle. Each row carries a key describing the item it was made
/// from (`key(for:)`); a changed item gets a new key and is recomputed. Pure cache: dropped on a
/// schema or Vision revision change. Thread-safe.
public final class SimilarityStore: @unchecked Sendable {
    public static let schemaVersion: Int64 = 1
    public static var defaultURL: URL { ReclaimPaths.caches.appending(path: "similarity.sqlite") }

    public struct Entry: @unchecked Sendable {
        public var print: FeaturePrints.Print?
        public var signature: PixelSignature?
        public var middleSignature: PixelSignature?
        public init(print: FeaturePrints.Print? = nil, signature: PixelSignature? = nil, middleSignature: PixelSignature? = nil) {
            self.print = print
            self.signature = signature
            self.middleSignature = middleSignature
        }
    }

    let db: SQLiteDatabase
    private let lock = NSLock()

    func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }

    public init(url: URL = SimilarityStore.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try SQLiteDatabase(path: url.path, readOnly: false)
        try db.execute("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL;")
        // Prints from another Vision revision can't be compared with new ones.
        let version = Self.schemaVersion * 1000 + Int64(VNGenerateImageFeaturePrintRequest.currentRevision)
        var stored: Int64 = 0
        try db.query("PRAGMA user_version") { stored = $0.int(0) }
        if stored != version {
            try db.execute("""
                DROP TABLE IF EXISTS items;
                CREATE TABLE items (id TEXT PRIMARY KEY, key TEXT NOT NULL, print BLOB, sig BLOB, mid_sig BLOB);
                PRAGMA user_version = \(version);
                """)
        }
        try db.execute("CREATE TABLE IF NOT EXISTS features (id TEXT PRIMARY KEY, key TEXT NOT NULL, data BLOB NOT NULL);")
        try db.execute("CREATE TABLE IF NOT EXISTS clutter (id TEXT PRIMARY KEY, key TEXT NOT NULL, data BLOB NOT NULL);")
    }

    /// What the cached values were made from: a change (edit, new render, size) recomputes.
    public static func key(for a: AssetRecord) -> String {
        "\(a.creationDate?.timeIntervalSince1970 ?? 0)|\(a.pixelWidth)x\(a.pixelHeight)|\(a.hasAdjustments ? 1 : 0)|\(a.knownBytes)"
    }

    /// Cached entries whose key still matches.
    public func entries(for assets: [AssetRecord]) throws -> [String: Entry] {
        let wanted = Dictionary(assets.map { ($0.localIdentifier, Self.key(for: $0)) }, uniquingKeysWith: { a, _ in a })
        lock.lock(); defer { lock.unlock() }
        var out: [String: Entry] = [:]
        try db.query("SELECT id, key, print, sig, mid_sig FROM items") { r in
            guard let id = r.string(0), let key = wanted[id], key == r.string(1) else { return }
            out[id] = Entry(print: r.data(2).flatMap(FeaturePrints.Print.init(data:)),
                            signature: r.data(3).flatMap { try? Self.decoder.decode(PixelSignature.self, from: $0) },
                            middleSignature: r.data(4).flatMap { try? Self.decoder.decode(PixelSignature.self, from: $0) })
        }
        return out
    }

    public func save(_ a: AssetRecord, _ e: Entry) throws {
        lock.lock(); defer { lock.unlock() }
        try db.query("INSERT OR REPLACE INTO items(id, key, print, sig, mid_sig) VALUES (?,?,?,?,?)", [
            .text(a.localIdentifier), .text(Self.key(for: a)),
            e.print?.data.map(SQLiteDatabase.Value.blob) ?? .null,
            Self.blob(e.signature), Self.blob(e.middleSignature),
        ])
    }

    /// Bump when `ShotAnalyzer` measures something differently.
    static let featuresVersion = 2

    /// Cached shot features whose item key still matches.
    public func features(for assets: [AssetRecord]) throws -> [String: ShotFeatures] {
        let wanted = Dictionary(assets.map { ($0.localIdentifier, Self.key(for: $0) + "|f\(Self.featuresVersion)") }, uniquingKeysWith: { a, _ in a })
        lock.lock(); defer { lock.unlock() }
        var out: [String: ShotFeatures] = [:]
        try db.query("SELECT id, key, data FROM features") { r in
            guard let id = r.string(0), let key = wanted[id], key == r.string(1),
                  let data = r.data(2), let f = try? Self.decoder.decode(ShotFeatures.self, from: data) else { return }
            out[id] = f
        }
        return out
    }

    public func save(_ a: AssetRecord, features f: ShotFeatures) throws {
        lock.lock(); defer { lock.unlock() }
        try db.query("INSERT OR REPLACE INTO features(id, key, data) VALUES (?,?,?)",
                     [.text(a.localIdentifier), .text(Self.key(for: a) + "|f\(Self.featuresVersion)"), Self.blob(f)])
    }

    static func blob<T: Encodable>(_ v: T?) -> SQLiteDatabase.Value {
        v.flatMap { try? encoder.encode($0) }.map(SQLiteDatabase.Value.blob) ?? .null
    }

    static let encoder: PropertyListEncoder = { let e = PropertyListEncoder(); e.outputFormat = .binary; return e }()
    static let decoder = PropertyListDecoder()
}
