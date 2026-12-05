import Foundation
import Testing
@testable import ReclaimCore

private func video(_ id: String, favorite: Bool = false, otherAlbums: Int = 0, excluded: String? = nil) -> VideoCandidate {
    VideoCandidate(id: id, creationDate: nil, duration: 12, pixelWidth: 3840, pixelHeight: 2160, bytes: 100_000_000,
                   isFavorite: favorite, albumCount: otherAlbums + 1, hasLocation: false, filename: "\(id).mov",
                   excludedBecause: excluded, otherAlbumCount: otherAlbums)
}

/// CLAUDE.md → Safety rules: favorites and items in the person's own albums are never pre-checked.
@Test func preselectionSkipsFavoritesAlbumsAndExcluded() {
    let list = [video("plain"), video("fav", favorite: true), video("album", otherAlbums: 1),
                video("both", favorite: true, otherAlbums: 2), video("slomo", excluded: "Slow motion")]
    #expect(ReencodeCandidates.preselected(list) == ["plain"])
}
