import CoreGraphics
import Foundation

/// A tiny grayscale picture of an image, for telling "the same photo, rendered differently"
/// (re-encoded, resized, other color handling) apart from "another photo of the same moment".
/// Vision feature prints rank candidates well but are too coarse for that decision (M2 spike).
public struct PixelSignature: Sendable, Hashable, Codable {
    public static let side = 32
    /// side × side 8-bit luminance, as rendered.
    public var pixels: Data
    /// 64-bit difference hash (9×8 gradient signs).
    public var dHash: UInt64
    /// `pixels` with mean 0 and unit variance (empty when the image is flat). Derived.
    public private(set) var values: [Float] = []

    enum CodingKeys: String, CodingKey { case pixels, dHash }

    public init?(_ image: CGImage) {
        guard let small = Self.gray(image, width: Self.side, height: Self.side),
              let hashGrid = Self.gray(image, width: 9, height: 8) else { return nil }
        var h: UInt64 = 0
        for y in 0..<8 { for x in 0..<8 { h = h << 1 | (hashGrid[y * 9 + x] < hashGrid[y * 9 + x + 1] ? 1 : 0) } }
        self.init(pixels: Data(small.map { UInt8($0) }), dHash: h)
    }

    public init(pixels: Data, dHash: UInt64) {
        self.pixels = pixels
        self.dHash = dHash
        values = Self.normalize(pixels)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(pixels: try c.decode(Data.self, forKey: .pixels), dHash: try c.decode(UInt64.self, forKey: .dHash))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(pixels, forKey: .pixels)
        try c.encode(dHash, forKey: .dHash)
    }

    static func normalize(_ pixels: Data) -> [Float] {
        let xs = pixels.map(Float.init)
        guard !xs.isEmpty else { return [] }
        let mean = xs.reduce(0, +) / Float(xs.count)
        let sd = (xs.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Float(xs.count)).squareRoot()
        return sd < 1e-3 ? [] : xs.map { ($0 - mean) / sd }
    }

    /// Normalized cross-correlation, −1…1; 1 = same picture up to brightness/contrast.
    public func correlation(_ other: PixelSignature) -> Double {
        guard values.count == other.values.count, !values.isEmpty else { return 0 }
        var s: Float = 0
        for i in values.indices { s += values[i] * other.values[i] }
        return Double(s / Float(values.count))
    }

    /// Correlation of two images at `side` × `side`: catches small differences (text, scores on
    /// a screenshot) that the 32 px signature can't see.
    public static func fineCorrelation(_ a: CGImage, _ b: CGImage, side: Int = 128) -> Double {
        guard let x = gray(a, width: side, height: side), let y = gray(b, width: side, height: side) else { return 0 }
        let nx = normalize(Data(x.map { UInt8($0) })), ny = normalize(Data(y.map { UInt8($0) }))
        guard nx.count == ny.count, !nx.isEmpty else { return 0 }
        var s: Float = 0
        for i in nx.indices { s += nx[i] * ny[i] }
        return Double(s / Float(nx.count))
    }

    public func hashDistance(_ other: PixelSignature) -> Int { (dHash ^ other.dHash).nonzeroBitCount }

    /// Draws the image into a width × height 8-bit gray buffer (stretching; callers compare
    /// images whose aspect ratios already agree).
    static func gray(_ image: CGImage, width: Int, height: Int) -> [Float]? {
        var buf = [UInt8](repeating: 0, count: width * height)
        let ok = buf.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return ok ? buf.map(Float.init) : nil
    }
}
