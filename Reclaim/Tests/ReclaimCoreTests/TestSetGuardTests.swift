import Foundation
import Testing
@testable import ReclaimCore

@Test func guardRefusesAnythingNotRegisteredAndInAlbum() {
    let v = TestSetGuard.violations(["a", "b", "c", "d"], albumMembers: ["a", "b"], registered: ["a", "c"])
    #expect(v == ["b", "c", "d"])   // b: not registered, c: not in album, d: neither
    #expect(TestSetGuard.violations(["a"], albumMembers: ["a"], registered: ["a"]).isEmpty)
}

@Test func registryRoundTripsAndRemoves() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "reclaim-registry-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: url) }
    let r = TestSetRegistry(url: url)
    #expect(try r.load().isEmpty)
    try r.add([.init(localIdentifier: "x", sourceIdentifier: "real-1", note: "favorite"),
               .init(localIdentifier: "y", sourceIdentifier: nil, note: "plain")])
    #expect(try r.load().map(\.localIdentifier) == ["x", "y"])
    try r.remove(["x"])
    #expect(try r.load().map(\.localIdentifier) == ["y"])
}

@Test func guardAllowsTrialAlbumMembersButNothingElse() {
    // a: registered test copy in the test album; t: in the trial album; x: neither.
    let v = TestSetGuard.violations(["a", "t", "x"], albumMembers: ["a"], registered: ["a"], trialMembers: ["t"])
    #expect(v == ["x"])
    // A registered item outside both albums is refused.
    #expect(TestSetGuard.violations(["r"], albumMembers: [], registered: ["r"], trialMembers: []) == ["r"])
}

@Test func trialLimitCountsOriginalsNotReplacements() {
    let members: Set = ["o1", "o2", "r1", "r2"]
    #expect(TestSetGuard.trialOriginals(members, replacements: ["r1", "r2"]) == ["o1", "o2"])
}

/// `--remove-test-set` must never delete Reclaim's replacement of a real (trial) video: after
/// the trial that replacement *is* the person's video.
@Test func testMaterialExcludesReplacementsOfRealVideos() {
    let entries: [TestSetRegistry.Entry] = [
        .init(localIdentifier: "copy1", sourceIdentifier: "real-source", note: "plain"),
        .init(localIdentifier: "rep-of-copy1", sourceIdentifier: "copy1", note: "replacement of copy1"),
        .init(localIdentifier: "rep-of-rep", sourceIdentifier: "rep-of-copy1", note: "replacement of rep-of-copy1"),
        .init(localIdentifier: "rep-of-trial", sourceIdentifier: "trial-original", note: "replacement of trial-original"),
        .init(localIdentifier: "similar", sourceIdentifier: "real-photo", note: "similar test, favorite"),
    ]
    let ids = Set(TestSetImporter.testMaterial(entries).map(\.localIdentifier))
    #expect(ids == ["copy1", "rep-of-copy1", "rep-of-rep", "similar"])
}

/// Only release.sh builds (RECLAIM_RELEASE) lift the guard; tests and dev builds stay locked.
@Test func guardIsLockedOutsideReleaseBuilds() {
    #expect(!TestSetGuard.isLifted)
    #expect(ReencodeCandidates.defaultScope == .testSet)
}
