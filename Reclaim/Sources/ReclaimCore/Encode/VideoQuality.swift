import Accelerate
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Compares an encode with its original: PSNR of luma at evenly spaced frames, and a
/// side-by-side still for looking at. A rough objective check next to visual comparison;
/// HDR frames are tone-mapped the same way for both files, so values are relative.
public enum VideoQuality {
    public struct Report: Sendable {
        public var psnr: [Double]          // dB per sampled frame (∞ for identical frames is capped at 99)
        public var mean: Double { psnr.isEmpty ? 0 : psnr.reduce(0, +) / Double(psnr.count) }
        public var minimum: Double { psnr.min() ?? 0 }
    }

    public static func compare(_ original: URL, _ encoded: URL, samples: Int = 8, maxDimension: CGFloat = 960) async throws -> Report {
        let duration = try await AVURLAsset(url: original).load(.duration).seconds
        let a = generator(original, maxDimension), b = generator(encoded, maxDimension)
        var values: [Double] = []
        for i in 0..<samples {
            try Task.checkCancellation()
            let t = CMTime(seconds: duration * (Double(i) + 0.5) / Double(samples), preferredTimescale: 600)
            let (ia, _) = try await a.image(at: t)
            let (ib, _) = try await b.image(at: t)
            values.append(psnr(ia, ib))
        }
        return Report(psnr: values)
    }

    /// Writes original | encoded at the middle of the video as a PNG.
    public static func sideBySide(_ original: URL, _ encoded: URL, to png: URL, maxDimension: CGFloat = 1280) async throws {
        let duration = try await AVURLAsset(url: original).load(.duration).seconds
        let t = CMTime(seconds: duration / 2, preferredTimescale: 600)
        let (ia, _) = try await generator(original, maxDimension).image(at: t)
        let (ib, _) = try await generator(encoded, maxDimension).image(at: t)
        let w = ia.width, h = ia.height
        guard let ctx = CGContext(data: nil, width: w * 2 + 8, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.setFillColor(gray: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: w * 2 + 8, height: h))
        ctx.draw(ia, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.draw(ib, in: CGRect(x: w + 8, y: 0, width: w, height: h))
        guard let image = ctx.makeImage(),
              let dest = CGImageDestinationCreateWithURL(png as CFURL, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, nil)
        CGImageDestinationFinalize(dest)
    }

    static func generator(_ url: URL, _ maxDimension: CGFloat) -> AVAssetImageGenerator {
        let g = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        g.appliesPreferredTrackTransform = true
        g.requestedTimeToleranceBefore = .zero
        g.requestedTimeToleranceAfter = .zero
        g.maximumSize = CGSize(width: maxDimension, height: maxDimension)
        return g
    }

    /// PSNR of the luma of two images, drawn at the first image's size.
    static func psnr(_ a: CGImage, _ b: CGImage) -> Double {
        let w = a.width, h = a.height
        let la = luma(a, w, h), lb = luma(b, w, h)
        guard la.count == lb.count, !la.isEmpty else { return 0 }
        var diff = [Float](repeating: 0, count: la.count)
        vDSP.subtract(la, lb, result: &diff)
        let mse = Double(vDSP.meanSquare(diff))
        return mse == 0 ? 99 : min(99, 10 * log10(255 * 255 / mse))
    }

    static func luma(_ image: CGImage, _ w: Int, _ h: Int) -> [Float] {
        var bytes = [UInt8](repeating: 0, count: w * h)
        bytes.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return vDSP.integerToFloatingPoint(bytes, floatingPointType: Float.self)
    }
}
