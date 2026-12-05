import CoreGraphics
import Foundation
import Vision

/// What M4's scorer knows about one photo, measured on a ~1024 px render (ARCHITECTURE.md →
/// Similarity & scoring). Plain data, cached in `SimilarityStore`.
public struct ShotFeatures: Sendable, Hashable, Codable {
    public struct Face: Sendable, Hashable, Codable {
        /// Vision face capture quality, 0…1 (pose, blur, lighting, expression).
        public var quality: Double?
        /// Eye opening (height / width of the eye outline), the smaller of the two eyes. Open
        /// eyes measure roughly 0.2–0.45; looking down or sunglasses gives 0.12–0.15; a real
        /// blink ~0.09 (calibrated on real groups, 2026-12-04).
        public var eyeOpening: Double?
        /// Face height as a fraction of the image height.
        public var size: Double
        /// The face box touches the image edge (cut off).
        public var isCutOff: Bool

        public init(quality: Double?, eyeOpening: Double?, size: Double, isCutOff: Bool) {
            self.quality = quality
            self.eyeOpening = eyeOpening
            self.size = size
            self.isCutOff = isCutOff
        }
    }

    /// Variance of the Laplacian on the faces, else the salient region, else the whole image.
    /// Only comparable between shots of the same scene.
    public var sharpness: Double
    /// Faces big enough to matter (≥ `ShotAnalyzer.minFaceSize` of the image height).
    public var faces: [Face]
    /// Vision aesthetics overall score, −1…1.
    public var aesthetics: Double?
    public var isUtility: Bool
    /// Fractions of pixels blown out (≥ 250) and crushed (≤ 5).
    public var highlights: Double
    public var shadows: Double

    public init(sharpness: Double, faces: [Face] = [], aesthetics: Double? = nil, isUtility: Bool = false,
                highlights: Double = 0, shadows: Double = 0) {
        self.sharpness = sharpness
        self.faces = faces
        self.aesthetics = aesthetics
        self.isUtility = isUtility
        self.highlights = highlights
        self.shadows = shadows
    }
}

/// Measures `ShotFeatures` with Vision and plain pixel maths. Read-only, no state.
public enum ShotAnalyzer {
    public static let side: CGFloat = 1024
    /// Faces smaller than this fraction of the image height are background people.
    public static let minFaceSize = 0.06

    public static func features(of image: CGImage) async throws -> ShotFeatures {
        let size = CGSize(width: image.width, height: image.height)

        var faces: [FaceObservation] = try await DetectFaceLandmarksRequest().perform(on: image, orientation: nil)
        faces = faces.filter { $0.boundingBox.height >= minFaceSize }
        if !faces.isEmpty {
            var quality = DetectFaceCaptureQualityRequest()
            quality.inputFaceObservations = faces
            let rated = try await quality.perform(on: image, orientation: nil)
            // Results come back in input order, but their boxes aren't bit-identical to the
            // inputs (matching on equality lost ~90% of the scores); use the nearest centre.
            faces = faces.map { f in
                var f = f
                let c = CGPoint(x: f.boundingBox.cgRect.midX, y: f.boundingBox.cgRect.midY)
                let nearest = rated.min { a, b in
                    hypot(a.boundingBox.cgRect.midX - c.x, a.boundingBox.cgRect.midY - c.y)
                        < hypot(b.boundingBox.cgRect.midX - c.x, b.boundingBox.cgRect.midY - c.y)
                }
                f.captureQuality = nearest?.captureQuality ?? f.captureQuality
                return f
            }
        }
        let faceRows = faces.map { f in
            let box = f.boundingBox.cgRect
            let cut = box.minX <= 0.01 || box.minY <= 0.01 || box.maxX >= 0.99 || box.maxY >= 0.99
            return ShotFeatures.Face(quality: f.captureQuality.map { Double($0.score) },
                                     eyeOpening: f.landmarks.flatMap { eyeOpening($0, size: size) },
                                     size: Double(box.height), isCutOff: cut)
        }

        let aesthetics = try? await CalculateImageAestheticsScoresRequest().perform(on: image, orientation: nil)

        // Where to measure sharpness: faces, else the salient region, else everything.
        var region: CGRect?
        if !faces.isEmpty {
            region = faces.map(\.boundingBox.cgRect).reduce(CGRect.null) { $0.union($1) }
        } else if let saliency = try? await GenerateAttentionBasedSaliencyImageRequest().perform(on: image, orientation: nil),
                  !saliency.salientObjects.isEmpty {
            region = saliency.salientObjects.map(\.boundingBox.cgRect).reduce(CGRect.null) { $0.union($1) }
        }

        guard let gray = GrayImage(image) else { throw FeaturePrints.PrintError.noImage }
        let (hi, lo) = gray.clipping()
        return ShotFeatures(sharpness: gray.laplacianVariance(in: region), faces: faceRows,
                            aesthetics: aesthetics.map { Double($0.overallScore) }, isUtility: aesthetics?.isUtility ?? false,
                            highlights: hi, shadows: lo)
    }

    /// Smaller eye's height / width from the landmark outlines.
    static func eyeOpening(_ l: FaceObservation.Landmarks2D, size: CGSize) -> Double? {
        func ratio(_ r: FaceObservation.Landmarks2D.Region) -> Double? {
            let pts = r.pointsInImageCoordinates(size)
            guard pts.count >= 4, let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(),
                  let minY = pts.map(\.y).min(), let maxY = pts.map(\.y).max(), maxX - minX > 1 else { return nil }
            return Double((maxY - minY) / (maxX - minX))
        }
        let xs = [ratio(l.leftEye), ratio(l.rightEye)].compactMap { $0 }
        return xs.min()
    }
}

/// An 8-bit grayscale copy of an image, for sharpness and exposure.
struct GrayImage {
    let width: Int, height: Int
    let pixels: [UInt8]

    init?(_ image: CGImage) {
        let width = image.width, height = image.height
        self.width = width; self.height = height
        var buf = [UInt8](repeating: 0, count: width * height)
        let ok = buf.withUnsafeMutableBytes { ptr -> Bool in
            guard let ctx = CGContext(data: ptr.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        pixels = buf
    }

    init(width: Int, height: Int, pixels: [UInt8]) {
        self.width = width; self.height = height; self.pixels = pixels
    }

    /// Variance of the 4-neighbour Laplacian inside `region` (normalized, lower-left origin,
    /// as Vision gives it), or the whole image.
    func laplacianVariance(in region: CGRect? = nil) -> Double {
        var x0 = 1, x1 = width - 1, y0 = 1, y1 = height - 1
        if let r = region, !r.isNull, r.width > 0, r.height > 0 {
            x0 = max(1, Int(r.minX * Double(width))); x1 = min(width - 1, Int(r.maxX * Double(width)))
            // Vision's origin is bottom-left; rows here run top-down.
            y0 = max(1, Int((1 - r.maxY) * Double(height))); y1 = min(height - 1, Int((1 - r.minY) * Double(height)))
        }
        guard x1 - x0 > 2, y1 - y0 > 2 else { return 0 }
        var sum = 0.0, sumSq = 0.0, n = 0.0
        pixels.withUnsafeBufferPointer { p in
            for y in y0..<y1 {
                let row = y * width
                for x in x0..<x1 {
                    let c = Int(p[row + x])
                    let v = Double(Int(p[row + x - 1]) + Int(p[row + x + 1]) + Int(p[row - width + x]) + Int(p[row + width + x]) - 4 * c)
                    sum += v; sumSq += v * v; n += 1
                }
            }
        }
        let mean = sum / n
        return sumSq / n - mean * mean
    }

    /// Fractions of pixels ≥ 250 and ≤ 5.
    func clipping() -> (highlights: Double, shadows: Double) {
        var hi = 0, lo = 0
        for v in pixels { if v >= 250 { hi += 1 } else if v <= 5 { lo += 1 } }
        let n = Double(max(1, pixels.count))
        return (Double(hi) / n, Double(lo) / n)
    }
}
