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
