import Foundation
import Testing
@testable import ReclaimCore

private func group(_ ids: [String], keep: String) -> ScoredGroup {
    ScoredGroup(group: SimilarGroup(kind: .photos, assetIDs: ids),
                picks: ids.map { ShotPick(assetID: $0, score: $0 == keep ? 1 : 0.5, reasons: [], isKeeper: $0 == keep, isProtected: false) })
}

@Test func suggestionIsTheStartingPointAndThePersonDecides() {
    let g = group(["a", "b", "c"], keep: "b")
    var r = SimilarReview()
    #expect(r.keep(for: g) == ["b"])
    r.toggle("c", in: g)              // keep c as well
    r.toggle("b", in: g)              // and drop Reclaim's pick
    #expect(r.keep(for: g) == ["c"])
    #expect(!r.isConfirmed(g))
    r.confirm(g)
    #expect(r.isConfirmed(g))
    #expect(r.decision(for: g)?.remove == ["a", "b"])
}

@Test func aGroupAlwaysKeepsOne() {
    let g = group(["a", "b"], keep: "a")
    var r = SimilarReview()
    let changed = r.toggle("a", in: g)
    #expect(!changed)
    #expect(r.keep(for: g) == ["a"])
}

@Test func keepAllRemovesNothing() {
    let g = group(["a", "b"], keep: "a")
    var r = SimilarReview()
    r.keepAll(g)
    #expect(r.isConfirmed(g))
    #expect(r.decision(for: g)?.remove == [])
}

@Test func changedGroupStartsOver() {
    var r = SimilarReview()
    r.toggle("b", in: group(["a", "b"], keep: "a"))
    let grown = group(["a", "b", "c"], keep: "a")   // same id (first member), new shot added
    #expect(r.decision(for: grown) == nil)
    #expect(r.keep(for: grown) == ["a"])
}

@Test func agreementCountsConfirmedPicks() {
    let g1 = group(["a", "b"], keep: "a"), g2 = group(["c", "d"], keep: "c"), g3 = group(["e", "f"], keep: "e"),
        g4 = group(["g", "h"], keep: "g")
    var r = SimilarReview()
    r.confirm(g1)                                       // agreed
    r.toggle("d", in: g2); r.toggle("c", in: g2); r.confirm(g2)   // disagreed
    r.keepAll(g3)                                       // kept whole: not counted
    r.toggle("h", in: g4)                               // not confirmed: not counted
    let a = r.agreement(in: [g1, g2, g3, g4])
    #expect(a.agreed == 1 && a.total == 2)
}

@Test func reviewSurvivesASaveAndLoad() throws {
    let url = FileManager.default.temporaryDirectory.appending(path: "similar-review-\(UUID()).json")
    defer { try? FileManager.default.removeItem(at: url) }
    let g = group(["a", "b"], keep: "a")
    var r = SimilarReview()
    r.confirm(g)
    try r.save(url)
    #expect(SimilarReview.load(url).isConfirmed(g))
}
