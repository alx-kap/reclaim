import AppKit
import AVFoundation
import Foundation
import ImageIO
import Photos
import Vision

/// Vision feature prints for comparing a Messages attachment with Photos items
/// (ARCHITECTURE.md → Similarity). Small renders only (≈512 px); read-only on both sides.
public enum FeaturePrints {
    public enum PrintError: Error { case noImage, noPrint }

    /// A print, archived so it can be cached (VNFeaturePrintObservation is NSSecureCoding).
    public struct Print: @unchecked Sendable {
        public let observation: VNFeaturePrintObservation
        public func distance(to other: Print) -> Double? {
            var d: Float = 0
            do { try observation.computeDistance(&d, to: other.observation) } catch { return nil }
            return Double(d)
        }
        public var data: Data? { try? NSKeyedArchiver.archivedData(withRootObject: observation, requiringSecureCoding: true) }
        public init(observation: VNFeaturePrintObservation) { self.observation = observation }
        public init?(data: Data) {
            guard let o = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: data) else { return nil }
            observation = o
        }
    }

    public static let side: CGFloat = 512

    public static func print(_ image: CGImage) throws -> Print {
        let request = VNGenerateImageFeaturePrintRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        guard let o = request.results?.first as? VNFeaturePrintObservation else { throw PrintError.noPrint }
        return Print(observation: o)
    }

    /// First frame of a video or the (oriented) image, scaled down.
    public static func image(ofFile path: String, isVideo: Bool, side: CGFloat = side) async throws -> CGImage {
        let url = URL(fileURLWithPath: path)
        if isVideo {
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: side, height: side)
            return try await gen.image(at: .zero).image
        }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
              ] as CFDictionary) else { throw PrintError.noImage }
        return img
    }

    /// A Photos item's current render (its poster frame for videos), downloading a small
    /// derivative from iCloud when needed.
    public static func image(ofAsset id: String, side: CGFloat = side) async throws -> CGImage {
        let opts = PHFetchOptions(); opts.includeHiddenAssets = true
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: opts).firstObject else { throw PrintError.noImage }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        let box = Once()
        return try await withCheckedThrowingContinuation { c in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: side, height: side),
                                                  contentMode: .aspectFit, options: options) { image, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                guard box.claim() else { return }
                if let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) { c.resume(returning: cg) }
                else { c.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? PrintError.noImage) }
            }
        }
    }

    /// First frame of a Photos video's original, only if the file is already on this Mac
    /// (nothing is downloaded); nil otherwise.
    public static func localFirstFrame(ofAsset id: String, side: CGFloat = side) async -> CGImage? {
        let opts = PHFetchOptions(); opts.includeHiddenAssets = true
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: opts).firstObject else { return nil }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.version = .original
        options.deliveryMode = .highQualityFormat
        let box = Once()
        let av: AVAsset? = await withCheckedContinuation { c in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { a, _, _ in
                guard box.claim() else { return }
                c.resume(returning: a.map { PhotosVideo.UncheckedAsset($0) }?.value)
            }
        }
        guard let av else { return nil }
        let gen = AVAssetImageGenerator(asset: av)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: side, height: side)
        return try? await gen.image(at: .zero).image
    }

    final class Once: @unchecked Sendable {
        private let lock = NSLock(); private var done = false
        func claim() -> Bool { lock.lock(); defer { lock.unlock() }; if done { return false }; done = true; return true }
    }
}
