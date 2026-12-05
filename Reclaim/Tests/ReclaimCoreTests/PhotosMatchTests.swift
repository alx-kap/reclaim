import CoreGraphics
import Foundation
import Testing
@testable import ReclaimCore

@Suite struct PhotosMatchTests {
    let base = Date(timeIntervalSinceReferenceDate: 700_000_000)

    func asset(_ id: String, _ kind: AssetRecord.MediaKind = .image, date: Date, w: Int = 4032, h: Int = 3024,
               duration: Double = 0, bytes: Int64 = 3_000_000, source: AssetRecord.Source = .userLibrary) -> AssetRecord {
        AssetRecord(localIdentifier: id, mediaKind: kind, source: source, creationDate: date, pixelWidth: w, pixelHeight: h,
                    duration: duration, resources: [ResourceRecord(kind: kind == .video ? .video : .photo, uti: "x",
                                                                   filename: "f", bytes: bytes, isLocal: true)])
    }

    func facts(_ kind: AttachmentFacts.Kind = .image, capture: Date? = nil, zoned: Bool = true, message: Date? = nil,
               w: Int = 1600, h: Int = 1200, duration: Double = 0, bytes: Int64 = 500_000) -> AttachmentFacts {
        AttachmentFacts(kind: kind, captureDate: capture, captureDateHasZone: zoned, messageDate: message,
                        width: w, height: h, duration: duration, fileBytes: bytes)
    }

    @Test func identicalSizeIsFoundAnywhereInTheLibrary() {
        let lib = PhotosMatch.Library([asset("a", date: base.addingTimeInterval(-400 * 86_400), bytes: 777)])
        let c = PhotosMatch.candidates(for: facts(message: base, bytes: 777), in: lib)
        #expect(c.map(\.assetID) == ["a"])
        #expect(c.first?.evidence == .identicalFile)
    }

    @Test func captureTimeMatchesToTheSecond() {
        let lib = PhotosMatch.Library([asset("a", date: base.addingTimeInterval(1)), asset("b", date: base.addingTimeInterval(5))])
        let c = PhotosMatch.candidates(for: facts(capture: base), in: lib)
        #expect(c.first?.assetID == "a")
        #expect(c.first?.evidence == .sameCaptureTime)
        #expect(!c.contains { $0.assetID == "b" && $0.evidence == .sameCaptureTime })
    }

    @Test func unzonedCaptureTimeAllowsWholeZoneShifts() {
        #expect(PhotosMatch.captureDelta(3 * 3600 + 1, zoned: false, tolerance: 2) == 1)
        #expect(PhotosMatch.captureDelta(5.5 * 3600, zoned: false, tolerance: 2) == 0)
        #expect(PhotosMatch.captureDelta(3 * 3600 + 1, zoned: true, tolerance: 2) == nil)
        #expect(PhotosMatch.captureDelta(3 * 3600 + 400, zoned: false, tolerance: 2) == nil)
    }

    @Test func shapeMustAgree() {
        let lib = PhotosMatch.Library([
            asset("square", date: base, w: 3000, h: 3000),
            asset("turned", date: base, w: 3024, h: 4032),
            asset("same", date: base),
        ])
        let ids = Set(PhotosMatch.candidates(for: facts(message: base), in: lib).map(\.assetID))
        #expect(ids == ["turned", "same"])
    }

    @Test func videoDurationMustAgree() {
        let lib = PhotosMatch.Library([
            asset("v1", .video, date: base, w: 1920, h: 1080, duration: 12.0),
            asset("v2", .video, date: base, w: 1920, h: 1080, duration: 30.0),
            asset("img", .image, date: base, w: 1920, h: 1080),
        ])
        let ids = PhotosMatch.candidates(for: facts(.video, message: base, w: 1280, h: 720, duration: 12.3), in: lib).map(\.assetID)
        #expect(ids == ["v1"])
    }

    @Test func sharedAlbumItemsAreNotCandidates() {
        let lib = PhotosMatch.Library([asset("s", date: base, source: .sharedAlbum)])
        #expect(PhotosMatch.candidates(for: facts(message: base), in: lib).isEmpty)
    }

    @Test func exifDatesWithAndWithoutZone() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let (zoned, z) = AttachmentFacts.exifDate("2023:05:01 12:00:00", offset: "+02:00", timeZone: utc)
        #expect(z)
        #expect(zoned == ISO8601DateFormatter().date(from: "2023-05-01T10:00:00Z"))
        let (local, l) = AttachmentFacts.exifDate("2023:05:01 12:00:00", offset: nil, timeZone: utc)
        #expect(!l)
        #expect(local == ISO8601DateFormatter().date(from: "2023-05-01T12:00:00Z"))
        #expect(AttachmentFacts.exifDate("garbage", offset: nil, timeZone: utc).0 == nil)
    }

    @Test func pixelSignatureTellsSameFromDifferent() throws {
        let a = try #require(Self.gradient(width: 400, height: 300, shift: 0))
        let resized = try #require(Self.gradient(width: 200, height: 150, shift: 0))
        let other = try #require(Self.gradient(width: 400, height: 300, shift: 0.5))
        let sa = try #require(PixelSignature(a)), sr = try #require(PixelSignature(resized)), so = try #require(PixelSignature(other))
        #expect(sa.correlation(sr) > 0.995)
        #expect(sa.hashDistance(sr) <= 6)
        #expect(sa.correlation(so) < 0.9)
        #expect(PixelSignature.fineCorrelation(a, resized) > 0.985)
        // Survives the cache round trip.
        let data = try PropertyListEncoder().encode(sa)
        let back = try PropertyListDecoder().decode(PixelSignature.self, from: data)
        #expect(back.correlation(sr) == sa.correlation(sr))
    }

    /// A smooth two-dimensional pattern; `shift` moves it so the picture differs.
    static func gradient(width: Int, height: Int, shift: Double) -> CGImage? {
        var px = [UInt8](repeating: 0, count: width * height)
        for y in 0..<height {
            for x in 0..<width {
                let u = Double(x) / Double(width), v = Double(y) / Double(height)
                px[y * width + x] = UInt8(127.5 + 127 * sin(6 * (u + shift)) * cos(4 * v + shift * 3))
            }
        }
        let ctx = px.withUnsafeMutableBytes {
            CGContext(data: $0.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        }
        return ctx?.makeImage()
    }
}
