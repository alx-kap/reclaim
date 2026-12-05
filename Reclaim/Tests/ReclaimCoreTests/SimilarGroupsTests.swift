import Foundation
import Testing
@testable import ReclaimCore

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

private func photo(_ id: String, _ seconds: TimeInterval, w: Int = 4032, h: Int = 3024, screenshot: Bool = false,
                   hidden: Bool = false, shared: Bool = false) -> AssetRecord {
    AssetRecord(localIdentifier: id, mediaKind: .image, subtypes: screenshot ? .screenshot : [],
                source: shared ? .sharedAlbum : .userLibrary, isHidden: hidden,
                creationDate: t0.addingTimeInterval(seconds), pixelWidth: w, pixelHeight: h)
}

private func video(_ id: String, _ duration: TimeInterval, w: Int = 1920, h: Int = 1080, days: Double = 0) -> AssetRecord {
    AssetRecord(localIdentifier: id, mediaKind: .video, creationDate: t0.addingTimeInterval(days * 86_400),
                pixelWidth: w, pixelHeight: h, duration: duration)
}

@Test func runsChainShotsWithinTenSecondsOfTheSameShape() {
    let assets = [
        photo("a", 0), photo("b", 4), photo("c", 13),        // chained: 4 s, 9 s apart
        photo("d", 30),                                      // alone
        photo("e", 31, w: 3024, h: 4032),                    // rotated: same shape, joins d
        photo("f", 33, w: 4032, h: 2268),                    // 16:9: breaks the run
        photo("g", 34, w: 4032, h: 2268),
    ]
    let ids = SimilarRuns.runs(assets).map { $0.map(\.localIdentifier) }
    #expect(ids == [["a", "b", "c"], ["d", "e"], ["f", "g"]])
}

@Test func runsLeaveOutScreenshotsHiddenAndSharedAlbumItems() {
    let assets = [photo("a", 0), photo("s", 1, screenshot: true), photo("h", 2, hidden: true),
                  photo("x", 3, shared: true), photo("b", 5)]
    #expect(SimilarRuns.runs(assets).map { $0.map(\.localIdentifier) } == [["a", "b"]])
}

@Test func splitBreaksWhereNeighboursDiffer() {
    // Distances between neighbours: 0.2, 0.9, 0.3, nil (can't compare), 0.1
    let d: [String: Double?] = ["ab": 0.2, "bc": 0.9, "cd": 0.3, "de": nil, "ef": 0.1]
    let parts = SimilarRuns.split(["a", "b", "c", "d", "e", "f"], threshold: 0.45) { x, y in d[x + y] ?? nil }
    #expect(parts == [["a", "b"], ["c", "d"], ["e", "f"]])
}

@Test func splitDropsSingles() {
    let parts = SimilarRuns.split(["a", "b", "c"], threshold: 0.45) { _, _ in 1.0 }
    #expect(parts.isEmpty)
}

@Test func videoCandidatesNeedSameLengthAndFrameSize() {
    let assets = [
        video("a", 12.04), video("b", 11.96, w: 1080, h: 1920, days: 700),  // same to 0.1 s, rotated
        video("c", 12.2),                                                    // other length
        video("d", 12.0, w: 3840, h: 2160),                                  // other size
        video("e", 0.5), video("f", 0.5),                                    // too short
    ]
    #expect(DuplicateVideos.candidates(assets).map { $0.map(\.localIdentifier) } == [["a", "b"]])
}

@Test func clustersAreConnectedParts() {
    // 0–1 and 1–2 match (so 0, 1, 2 are one group); 3–4 match; 5 alone.
    let pairs: Set<[Int]> = [[0, 1], [1, 2], [3, 4]]
    #expect(DuplicateVideos.clusters(count: 6) { pairs.contains([$0, $1]) } == [[0, 1, 2], [3, 4]])
}

@Test func duplicateNeedsMatchingMiddleFrame() throws {
    let sky = try #require(PixelSignature(pixels: Data((0..<1024).map { UInt8(($0 / 32) * 8 % 256) }), dHash: 0) as PixelSignature?)
    let other = PixelSignature(pixels: Data((0..<1024).map { UInt8(($0 % 32) * 8 % 256) }), dHash: ~0)
    #expect(DuplicateVideos.isDuplicate(poster: (sky, sky), middle: (sky, sky)))
    #expect(!DuplicateVideos.isDuplicate(poster: (sky, sky), middle: (sky, other)))
    #expect(!DuplicateVideos.isDuplicate(poster: (sky, sky), middle: nil))
    #expect(!DuplicateVideos.isDuplicate(poster: (sky, other), middle: (sky, sky)))
}

@Test func splitBreaksWhenAShotDriftsFromTheFirst() {
    // Each step is small (0.2) but the scene keeps moving: 0.2, 0.4, 0.6 from the first shot.
    let pos: [String: Double] = ["a": 0, "b": 0.2, "c": 0.4, "d": 0.6, "e": 0.8]
    let d: (String, String) -> Double? = { x, y in abs(pos[x]! - pos[y]!) }
    #expect(SimilarRuns.split(["a", "b", "c", "d", "e"], threshold: 0.45, distance: d) == [["a", "b", "c", "d", "e"]])
    #expect(SimilarRuns.split(["a", "b", "c", "d", "e"], threshold: 0.45, maxDrift: 0.5, distance: d) == [["a", "b", "c"], ["d", "e"]])
}

/// Reclaim's own test albums don't make a photo "in an album" (protected).
@Test func scaffoldingAlbumsDontProtect() {
    let a = AssetRecord(localIdentifier: "copy", mediaKind: .image, userAlbumCount: 2)   // Reclaim Test + Test B
    let b = AssetRecord(localIdentifier: "real", mediaKind: .image, userAlbumCount: 1)
    let out = SimilarityFinder.discountingScaffolding([a, b], membership: ["copy": 1])
    #expect(out[0].userAlbumCount == 1)   // still in Test B, which stands in for a real album
    #expect(out[1].userAlbumCount == 1)
    #expect(!SimilarityFinder.discountingScaffolding([a], membership: ["copy": 2])[0].isProtectedFromAutoSelection)
}
