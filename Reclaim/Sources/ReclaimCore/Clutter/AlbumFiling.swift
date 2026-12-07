import Foundation
import Photos

/// The albums pinned to number keys 1–9 for filing during quick triage (M5 step 3), in key
/// order. Persisted in ~/Library/Application Support/Reclaim/pinned-albums.json.
public struct PinnedAlbums: Sendable, Codable, Equatable {
    public static let limit = 9
    public private(set) var ids: [String] = []

    public init(ids: [String] = []) { self.ids = Array(ids.prefix(Self.limit)) }

    /// Adds an album at the end (next free number). False when it's already pinned or all 9 are taken.
    @discardableResult
    public mutating func pin(_ id: String) -> Bool {
        guard !ids.contains(id), ids.count < Self.limit else { return false }
        ids.append(id)
        return true
    }

    public mutating func unpin(_ id: String) { ids.removeAll { $0 == id } }

    /// The album on number key `n` (1–9).
    public func album(forKey n: Int) -> String? { n >= 1 && n <= ids.count ? ids[n - 1] : nil }

    /// Drops albums that no longer exist; the rest move up.
    public mutating func keep(only existing: Set<String>) { ids.removeAll { !existing.contains($0) } }

    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "pinned-albums.json") }

    public static func load(from url: URL = defaultURL) -> PinnedAlbums {
        guard let data = try? Data(contentsOf: url), let p = try? JSONDecoder().decode(PinnedAlbums.self, from: data) else { return .init() }
        return PinnedAlbums(ids: p.ids)
    }

    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}

/// The person's own albums in Photos, for filing. Adding to or taking out of an album changes
/// no photo and deletes nothing. Reclaim's scaffolding albums ("Reclaim Test", "Reclaim Trial")
/// are never offered: nothing may be added to "Reclaim Trial" but by the author (CLAUDE.md).
public enum PhotoAlbums {
    public struct Album: Sendable, Hashable, Identifiable {
        public var id: String
        public var title: String
        public var count: Int
    }

    public static let excludedTitles: Set<String> = [TestSetGuard.albumTitle, TestSetGuard.trialAlbumTitle]

    public static func isOffered(title: String) -> Bool { !excludedTitles.contains(title) }

    /// Regular user albums (including ones in folders), by title.
    public static func userAlbums() -> [Album] {
        guard PhotoLibraryAccess.isGranted else { return [] }
        var out: [Album] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { c, _, _ in
            let title = c.localizedTitle ?? ""
            guard isOffered(title: title) else { return }
            out.append(Album(id: c.localIdentifier, title: title.isEmpty ? "Untitled" : title,
                             count: c.estimatedAssetCount == NSNotFound ? 0 : c.estimatedAssetCount))
        }
        return out.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// The albums (of `among`) the item is in.
    public static func albums(containing assetID: String, among: Set<String>) -> Set<String> {
        guard PhotoLibraryAccess.isGranted else { return [] }
        guard let asset = ReplaceEngine.fetch(assetID) else { return [] }
        return Set(ReplaceEngine.userAlbumIDs(asset)).intersection(among)
    }

    public enum AlbumError: Error, CustomStringConvertible {
        case notFound, notOffered
        public var description: String {
            switch self {
            case .notFound: "The album or the item is no longer in the library."
            case .notOffered: "Reclaim doesn't file items into its own albums."
            }
        }
    }

    /// Adds the item to the album, or takes it out. Returns whether it's in the album afterwards.
    @discardableResult
    public static func set(_ assetID: String, in albumID: String, to member: Bool) async throws -> Bool {
        guard let asset = ReplaceEngine.fetch(assetID),
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject
        else { throw AlbumError.notFound }
        guard isOffered(title: album.localizedTitle ?? "") else { throw AlbumError.notOffered }
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCollectionChangeRequest(for: album)
            if member { req?.addAssets([asset] as NSArray) } else { req?.removeAssets([asset] as NSArray) }
        }
        return !albums(containing: assetID, among: [albumID]).isEmpty
    }

    /// Makes a new top-level album; returns its identifier.
    public static func create(title: String) async throws -> String {
        guard isOffered(title: title) else { throw AlbumError.notOffered }
        final class Box: @unchecked Sendable { var id: String? }
        let box = Box()
        try await PHPhotoLibrary.shared().performChanges {
            box.id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = box.id else { throw AlbumError.notFound }
        return id
    }
}
