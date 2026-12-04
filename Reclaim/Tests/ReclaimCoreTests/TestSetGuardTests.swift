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
