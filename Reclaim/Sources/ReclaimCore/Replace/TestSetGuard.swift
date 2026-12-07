import Foundation
import Photos

/// Safety lock (CLAUDE.md → Safety rules): replace and delete may only touch
/// - imported test copies: in the "Reclaim Test" album *and* in the registry Reclaim wrote
///   when it created them (2026-12-04), or
/// - the author's trial set: videos the author put in the "Reclaim Trial" album themselves, at
///   most `trialLimit` originals (decided 2026-12-04 for the M3 20-video run), plus the
///   replacements Reclaim made of them (registered, and in the album via album carry-over).
/// Nothing else in the library passes. Never bypass this.
///
/// Public release builds (`release.sh`, compiled with `-D RECLAIM_RELEASE`) lift the lock: the
/// author decided on 2026-12-07 (M9) that those builds work on the whole library, still behind
/// Reclaim's own confirmation step and Apple's. Dev builds (`build.sh`) never define the flag,
/// so they stay locked to the test and trial albums.
public enum TestSetGuard {
    #if RECLAIM_RELEASE
    public static let isLifted = true
    #else
    public static let isLifted = false
    #endif

    public static let albumTitle = "Reclaim Test"
    public static let secondAlbumTitle = "Reclaim Test B"
    public static let trialAlbumTitle = "Reclaim Trial"
    public static let trialLimit = 25

    public enum GuardError: Error, Equatable, CustomStringConvertible {
        case noTestAlbum
        case notTestItems([String])
        case trialTooLarge(Int)
        public var description: String {
            switch self {
            case .noTestAlbum: "There is no \"\(TestSetGuard.albumTitle)\" or \"\(TestSetGuard.trialAlbumTitle)\" album; nothing may be changed."
            case .notTestItems(let ids): "Refused: \(ids.count) item(s) are neither test copies nor in \"\(TestSetGuard.trialAlbumTitle)\"."
            case .trialTooLarge(let n): "Refused: \"\(TestSetGuard.trialAlbumTitle)\" holds \(n) videos; the limit is \(TestSetGuard.trialLimit)."
            }
        }
    }

    /// Identifiers that fail the check (pure, for tests).
    public static func violations(_ ids: [String], albumMembers: Set<String>, registered: Set<String>,
                                  trialMembers: Set<String> = []) -> [String] {
        ids.filter { !(albumMembers.contains($0) && registered.contains($0)) && !trialMembers.contains($0) }
    }

    /// Trial originals: album members that aren't Reclaim's own replacements.
    public static func trialOriginals(_ members: Set<String>, replacements: Set<String>) -> Set<String> {
        members.subtracting(replacements)
    }

    /// Throws unless every identifier passes. Call it immediately before each `performChanges`
    /// that replaces or deletes, and when planning.
    public static func check(_ ids: [String], registry: TestSetRegistry = .init()) throws {
        guard !ids.isEmpty, !isLifted else { return }
        let testAlbums = userAlbums(titled: albumTitle), trialAlbums = userAlbums(titled: trialAlbumTitle)
        guard !testAlbums.isEmpty || !trialAlbums.isEmpty else { throw GuardError.noTestAlbum }
        let entries = try registry.load()
        let trial = members(of: trialAlbums)
        let replacements = Set(entries.filter { $0.note.hasPrefix("replacement") }.map(\.localIdentifier))
        let originals = trialOriginals(trial, replacements: replacements)
        if ids.contains(where: { trial.contains($0) }) && originals.count > trialLimit {
            throw GuardError.trialTooLarge(originals.count)
        }
        let bad = violations(ids, albumMembers: members(of: testAlbums), registered: Set(entries.map(\.localIdentifier)),
                             trialMembers: trial)
        if !bad.isEmpty { throw GuardError.notTestItems(bad) }
    }

    /// The identifiers that would pass `check` right now: for showing what a screen may change.
    /// Never a substitute for `check`, which still runs before every change.
    public static func allowed(_ ids: [String], registry: TestSetRegistry = .init()) -> Set<String> {
        if isLifted { return Set(ids) }
        let testAlbums = userAlbums(titled: albumTitle), trialAlbums = userAlbums(titled: trialAlbumTitle)
        guard !testAlbums.isEmpty || !trialAlbums.isEmpty, let entries = try? registry.load() else { return [] }
        var trial = members(of: trialAlbums)
        let replacements = Set(entries.filter { $0.note.hasPrefix("replacement") }.map(\.localIdentifier))
        if trialOriginals(trial, replacements: replacements).count > trialLimit { trial = [] }
        let bad = Set(violations(ids, albumMembers: members(of: testAlbums), registered: Set(entries.map(\.localIdentifier)),
                                 trialMembers: trial))
        return Set(ids).subtracting(bad)
    }

    /// Reclaim's own albums that don't count as the person's: "Reclaim Test" and "Reclaim Trial".
    /// ("Reclaim Test B" stands in for a real album, so test copies in it are protected like one.)
    public static var scaffoldingAlbums: [PHAssetCollection] { userAlbums(titled: albumTitle) + userAlbums(titled: trialAlbumTitle) }

    /// How many scaffolding albums each item is in (items in none are left out).
    public static func scaffoldingMembership() -> [String: Int] {
        var counts: [String: Int] = [:]
        for album in scaffoldingAlbums {
            for id in members(of: [album]) { counts[id, default: 0] += 1 }
        }
        return counts
    }

    static func members(of albums: [PHAssetCollection]) -> Set<String> {
        var ids = Set<String>()
        let o = PHFetchOptions(); o.includeHiddenAssets = true
        for album in albums {
            PHAsset.fetchAssets(in: album, options: o).enumerateObjects { a, _, _ in ids.insert(a.localIdentifier) }
        }
        return ids
    }

    static func userAlbums(titled title: String) -> [PHAssetCollection] {
        guard PhotoLibraryAccess.isGranted else { return [] }  // no access: no albums, nothing allowed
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
