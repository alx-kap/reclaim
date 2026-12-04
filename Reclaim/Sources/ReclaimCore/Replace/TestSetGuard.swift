import Foundation
import Photos

/// Development safety lock (CLAUDE.md → Safety rules, decided 2026-12-04): replace and delete
/// may only touch imported test copies. An item passes only if it is in the "Reclaim Test"
/// album *and* in the registry Reclaim wrote when it created the item. Never bypass this.
public enum TestSetGuard {
    public static let albumTitle = "Reclaim Test"
    public static let secondAlbumTitle = "Reclaim Test B"

    public enum GuardError: Error, Equatable, CustomStringConvertible {
        case noTestAlbum
        case notTestItems([String])
        public var description: String {
            switch self {
            case .noTestAlbum: "There is no \"\(TestSetGuard.albumTitle)\" album; nothing may be changed."
            case .notTestItems(let ids): "Refused: \(ids.count) item(s) are not registered test copies in \"\(TestSetGuard.albumTitle)\"."
            }
        }
    }

    /// Identifiers that fail the check (pure, for tests).
    public static func violations(_ ids: [String], albumMembers: Set<String>, registered: Set<String>) -> [String] {
        ids.filter { !albumMembers.contains($0) || !registered.contains($0) }
    }

    /// Throws unless every identifier is a registered test copy in the test album. Call it
    /// immediately before each `performChanges` that replaces or deletes.
    public static func check(_ ids: [String], registry: TestSetRegistry = .init()) throws {
        guard !ids.isEmpty else { return }
        let albums = userAlbums(titled: albumTitle)
        guard !albums.isEmpty else { throw GuardError.noTestAlbum }
        var members = Set<String>()
        for album in albums {
            PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { a, _, _ in members.insert(a.localIdentifier) }
        }
        let bad = violations(ids, albumMembers: members, registered: Set(try registry.load().map(\.localIdentifier)))
        if !bad.isEmpty { throw GuardError.notTestItems(bad) }
    }

    static func userAlbums(titled title: String) -> [PHAssetCollection] {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "localizedTitle == %@", title)
        var result: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options)
            .enumerateObjects { c, _, _ in result.append(c) }
        return result
    }
}

/// The list of items Reclaim created as test copies (or as replacements of test copies), in
/// ~/Library/Application Support/Reclaim/test-set.json.
public struct TestSetRegistry: Sendable {
    public struct Entry: Codable, Sendable, Equatable {
        public var localIdentifier: String
        public var sourceIdentifier: String?     // the real item it was copied from (never touched)
        public var note: String                  // e.g. "favorite", "hidden", "replacement of …"
        public var created: Date
        public init(localIdentifier: String, sourceIdentifier: String?, note: String, created: Date = Date()) {
            self.localIdentifier = localIdentifier; self.sourceIdentifier = sourceIdentifier
            self.note = note; self.created = created
        }
    }

    public var url: URL
    public init(url: URL = ReclaimPaths.support.appending(path: "test-set.json")) { self.url = url }

    public func load() throws -> [Entry] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601
        return try d.decode([Entry].self, from: Data(contentsOf: url))
    }

    public func add(_ entries: [Entry]) throws { try save(try load() + entries) }

    public func remove(_ ids: Set<String>) throws { try save(try load().filter { !ids.contains($0.localIdentifier) }) }

    func save(_ entries: [Entry]) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; e.outputFormatting = [.prettyPrinted, .sortedKeys]
        try e.encode(entries).write(to: url, options: .atomic)
    }
}
