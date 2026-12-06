import CoreGraphics
import Foundation
import Vision

/// What M5 knows about one photo for the clutter categories, measured on a ~512 px render.
/// Lighter than M4's `ShotFeatures` (no faces): it runs on every photo in the library.
/// Plain data, cached in `SimilarityStore` (`clutter` table).
public struct ClutterFeatures: Sendable, Hashable, Codable {
    /// Vision aesthetics overall score, −1…1 (nil when Vision gave none).
    public var aesthetics: Double?
    /// Vision's "utility" flag: documents, receipts, whiteboards, screenshots.
    public var isUtility: Bool
    /// Variance of the Laplacian in the sharpest of 4×4 tiles. A photo is blurry only when even
    /// its sharpest part is soft, so a sharp subject against a blurred background still passes.
    public var sharpness: Double
    /// Mean brightness, 0…1.
    public var brightness: Double

    public init(aesthetics: Double?, isUtility: Bool, sharpness: Double, brightness: Double) {
        self.aesthetics = aesthetics
        self.isUtility = isUtility
        self.sharpness = sharpness
        self.brightness = brightness
    }
}

public enum ClutterAnalyzer {
    public static let side: CGFloat = 512

    public static func features(of image: CGImage) async throws -> ClutterFeatures {
        let aesthetics = try? await CalculateImageAestheticsScoresRequest().perform(on: image, orientation: nil)
        guard let gray = GrayImage(image) else { throw FeaturePrints.PrintError.noImage }
        return ClutterFeatures(aesthetics: aesthetics.map { Double($0.overallScore) }, isUtility: aesthetics?.isUtility ?? false,
                               sharpness: gray.sharpestTileVariance(grid: 4), brightness: gray.meanBrightness())
    }
}

extension GrayImage {
    /// Laplacian variance of the sharpest tile in a `grid`×`grid` split.
    func sharpestTileVariance(grid: Int) -> Double {
        var best = 0.0
        let step = 1.0 / Double(grid)
        for gy in 0..<grid {
            for gx in 0..<grid {
                let r = CGRect(x: Double(gx) * step, y: Double(gy) * step, width: step, height: step)
                best = max(best, laplacianVariance(in: r))
            }
        }
        return best
    }

    func meanBrightness() -> Double {
        guard !pixels.isEmpty else { return 0 }
        var sum = 0
        for v in pixels { sum += Int(v) }
        return Double(sum) / Double(pixels.count) / 255
    }
}

extension SimilarityStore {
    /// Bump when `ClutterAnalyzer` measures something differently.
    static let clutterVersion = 1

    /// Cached clutter features whose item key still matches.
    public func clutterFeatures(for assets: [AssetRecord]) throws -> [String: ClutterFeatures] {
        let wanted = Dictionary(assets.map { ($0.localIdentifier, Self.key(for: $0) + "|c\(Self.clutterVersion)") }, uniquingKeysWith: { a, _ in a })
        return try withLock {
            var out: [String: ClutterFeatures] = [:]
            try db.query("SELECT id, key, data FROM clutter") { r in
                guard let id = r.string(0), let key = wanted[id], key == r.string(1),
                      let data = r.data(2), let f = try? Self.decoder.decode(ClutterFeatures.self, from: data) else { return }
                out[id] = f
            }
            return out
        }
    }

    public func save(_ a: AssetRecord, clutter f: ClutterFeatures) throws {
        try withLock {
            try db.query("INSERT OR REPLACE INTO clutter(id, key, data) VALUES (?,?,?)",
                         [.text(a.localIdentifier), .text(Self.key(for: a) + "|c\(Self.clutterVersion)"), Self.blob(f)])
        }
    }
}
