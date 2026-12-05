import Foundation
import Testing
@testable import ReclaimCore

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)

private func photo(_ id: String, favorite: Bool = false, edited: Bool = false, album: Int = 0,
                   w: Int = 4032, h: Int = 3024) -> AssetRecord {
    AssetRecord(localIdentifier: id, mediaKind: .image, isFavorite: favorite, hasAdjustments: edited,
                creationDate: t0, pixelWidth: w, pixelHeight: h, userAlbumCount: album)
}

private func face(quality: Double = 0.6, eyes: Double = 0.3, cut: Bool = false) -> ShotFeatures.Face {
    .init(quality: quality, eyeOpening: eyes, size: 0.2, isCutOff: cut)
}

private func score(_ assets: [AssetRecord], _ features: [String: ShotFeatures]) -> ScoredGroup {
    ShotScorer.score(SimilarGroup(kind: .photos, assetIDs: assets.map(\.localIdentifier)),
                     assets: Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) }), features: features)
}

@Test func sharperShotWinsWithoutFaces() {
    let g = score([photo("a"), photo("b"), photo("c")], [
        "a": .init(sharpness: 80, aesthetics: 0.2), "b": .init(sharpness: 200, aesthetics: 0.2), "c": .init(sharpness: 90, aesthetics: 0.2),
    ])
    #expect(g.keepers.map(\.assetID) == ["b"])
    #expect(g.keepers[0].reasons.contains(.sharpest))
    #expect(Set(g.proposed.map(\.assetID)) == ["a", "c"])
}

@Test func closedEyesLoseToASlightlySofterShot() {
    let g = score([photo("blink"), photo("open")], [
        "blink": .init(sharpness: 100, faces: [face(eyes: 0.30), face(eyes: 0.08)], aesthetics: 0.3),
        "open": .init(sharpness: 92, faces: [face(eyes: 0.30), face(eyes: 0.28)], aesthetics: 0.3),
    ])
    #expect(g.keepers.map(\.assetID) == ["open"])
    #expect(g.keepers[0].reasons.contains(.eyesOpen))
}

@Test func favoriteIsKeptAndNothingElse() {
    let g = score([photo("sharp"), photo("fav", favorite: true), photo("soft")], [
        "sharp": .init(sharpness: 300), "fav": .init(sharpness: 50), "soft": .init(sharpness: 40),
    ])
    #expect(g.keepers.map(\.assetID) == ["fav"])
    #expect(g.keepers[0].reasons.contains(.favorite))
    #expect(Set(g.proposed.map(\.assetID)) == ["sharp", "soft"])
}

/// CLAUDE.md: favorites, edited and album items are never proposed for removal.
@Test func protectedItemsAreNeverProposed() {
    let g = score([photo("fav", favorite: true), photo("edited", edited: true), photo("album", album: 1), photo("plain")], [:])
    #expect(g.proposed.map(\.assetID) == ["plain"])
    #expect(Set(g.keepers.map(\.assetID)) == ["fav", "edited", "album"])
}

@Test func missingFeaturesFallBackToMorePixels() {
    let g = score([photo("small", w: 2016, h: 1512), photo("big")], [:])
    #expect(g.keepers.map(\.assetID) == ["big"])
}

@Test func blownOutShotLosesOnLight() {
    let g = score([photo("blown"), photo("good")], [
        "blown": .init(sharpness: 100, aesthetics: 0.1, highlights: 0.2),
        "good": .init(sharpness: 100, aesthetics: 0.1, highlights: 0.01),
    ])
    #expect(g.keepers.map(\.assetID) == ["good"])
    #expect(g.keepers[0].reasons.contains(.bestExposure))
}

@Test func videoCopiesKeepTheBestCopy() {
    let a = AssetRecord(localIdentifier: "small", mediaKind: .video, creationDate: t0, pixelWidth: 1280, pixelHeight: 720, duration: 12,
                        resources: [ResourceRecord(kind: .video, uti: "public.mpeg-4", filename: "a.mp4", bytes: 5_000_000, isLocal: false)])
    let b = AssetRecord(localIdentifier: "full", mediaKind: .video, creationDate: t0.addingTimeInterval(86_400 * 700), pixelWidth: 1920, pixelHeight: 1080, duration: 12,
                        resources: [ResourceRecord(kind: .video, uti: "com.apple.quicktime-movie", filename: "b.mov", bytes: 18_000_000, isLocal: false)])
    let g = ShotScorer.score(videos: SimilarGroup(kind: .videos, assetIDs: ["small", "full"]), assets: ["small": a, "full": b])
    #expect(g.keepers.map(\.assetID) == ["full"])
    #expect(g.proposed.map(\.assetID) == ["small"])
}

@Test func laplacianSeesBlur() {
    // A checkerboard is sharp; the same board averaged with its neighbours is softer.
    let w = 64, h = 64
    let sharp = (0..<(w * h)).map { i in UInt8(((i % w) / 4 + (i / w) / 4) % 2 == 0 ? 0 : 255) }
    var soft = sharp
    for y in 1..<(h - 1) { for x in 1..<(w - 1) {
        let s = [sharp[y * w + x], sharp[y * w + x - 1], sharp[y * w + x + 1], sharp[(y - 1) * w + x], sharp[(y + 1) * w + x]].map(Int.init).reduce(0, +)
        soft[y * w + x] = UInt8(s / 5)
    } }
    #expect(GrayImage(width: w, height: h, pixels: sharp).laplacianVariance() > 2 * GrayImage(width: w, height: h, pixels: soft).laplacianVariance())
}

@Test func lookingDownIsNotABlink() {
    // 0.13 is someone looking down (real data); it must not count as closed eyes.
    let g = score([photo("down"), photo("up")], [
        "down": .init(sharpness: 120, faces: [face(eyes: 0.13)], aesthetics: 0.3),
        "up": .init(sharpness: 100, faces: [face(eyes: 0.30)], aesthetics: 0.3),
    ])
    #expect(g.keepers.map(\.assetID) == ["down"])
    #expect(!g.picks.flatMap(\.reasons).contains(.eyesOpen))
}

@Test func scoredKeeperAlwaysHasAReasonAndTiesAreCloseCalls() {
    let g = score([photo("a"), photo("b")], ["a": .init(sharpness: 100, aesthetics: 0.3), "b": .init(sharpness: 99, aesthetics: 0.3)])
    #expect(g.keepers[0].reasons == [.bestOverall])
    #expect(g.isCloseCall)
}

@Test func eyesOpenNeedsSomeoneWithClosedEyes() {
    // The other shot has no face at all (someone stepped out): that's not a blink.
    let g = score([photo("face"), photo("empty")], [
        "face": .init(sharpness: 100, faces: [face(eyes: 0.30)], aesthetics: 0.3),
        "empty": .init(sharpness: 100, aesthetics: 0.3),
    ])
    #expect(!g.picks.flatMap(\.reasons).contains(.eyesOpen))
}
