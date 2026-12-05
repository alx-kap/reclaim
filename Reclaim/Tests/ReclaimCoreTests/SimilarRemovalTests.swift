import Foundation
import Testing
@testable import ReclaimCore

private func plan(_ groups: [SimilarRemoval.Group], favorites: Set<String> = [], albums: [String: Set<String>] = [:],
                  scaffolding: Set<String> = []) -> [SimilarRemoval.Step] {
    SimilarRemoval.plan(groups, isFavorite: { favorites.contains($0) }, albums: { albums[$0] ?? [] }, scaffolding: scaffolding)
}

@Test func plainGroupJustRemoves() {
    let steps = plan([.init(groupID: "g", keep: ["a"], remove: ["b", "c"])])
    #expect(steps == [.init(groupID: "g", keeper: "a", remove: ["b", "c"], makeFavorite: false, addAlbums: [])])
    #expect(!steps[0].changesKeeper)
}

/// The person chose to remove a favorite and keep another shot: the kept one becomes the favorite.
@Test func keeperTakesOverAFavorite() {
    let steps = plan([.init(groupID: "g", keep: ["a"], remove: ["fav"])], favorites: ["fav"])
    #expect(steps[0].makeFavorite)
}

@Test func noFavoriteCarryWhenAKeptShotIsAlreadyOne() {
    let steps = plan([.init(groupID: "g", keep: ["a", "fav2"], remove: ["fav"])], favorites: ["fav", "fav2"])
    #expect(!steps[0].makeFavorite)
}

@Test func keeperJoinsTheRemovedShotsAlbumsButNotScaffolding() {
    let steps = plan([.init(groupID: "g", keep: ["a"], remove: ["b", "c"])],
                     albums: ["a": ["trip"], "b": ["trip", "family", "test"], "c": ["best"]], scaffolding: ["test"])
    #expect(steps[0].addAlbums == ["best", "family"])
}

@Test func groupsWithNothingToRemoveOrNoKeeperAreDropped() {
    #expect(plan([.init(groupID: "g", keep: ["a", "b"], remove: [])]).isEmpty)
    #expect(plan([.init(groupID: "g", keep: [], remove: ["a"])]).isEmpty)
}

/// Removal journal is its own file: the video engine never sees (or resumes) these items.
@Test func removalJournalIsSeparateFromTheVideoJournal() {
    #expect(SimilarRemover.journalURL != ReplaceJournal.defaultURL)
}
