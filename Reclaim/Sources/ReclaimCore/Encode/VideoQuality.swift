import Accelerate
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Compares an encode with its original: PSNR and SSIM of luma at evenly spaced frames, and a
/// side-by-side still for looking at. A rough objective check next to visual comparison;
/// HDR frames are tone-mapped the same way for both files, so values are relative.
public enum VideoQuality {
    public struct Report: Sendable {
        public var psnr: [Double]          // dB per sampled frame (∞ for identical frames is capped at 99)
        public var mean: Double { psnr.isEmpty ? 0 : psnr.reduce(0, +) / Double(psnr.count) }
        public var minimum: Double { psnr.min() ?? 0 }
        public var ssim: [Double] = []     // 0…1 per sampled frame; tracks visible structure better than PSNR
        public var ssimMean: Double { ssim.isEmpty ? 0 : ssim.reduce(0, +) / Double(ssim.count) }
        public var ssimMinimum: Double { ssim.min() ?? 0 }
    }

    /// `range`: the encode is a sample of the original starting at `start` (seconds), `length` long.
    public static func compare(_ original: URL, _ encoded: URL, samples: Int = 8, maxDimension: CGFloat = 960,
                               range: (start: Double, length: Double)? = nil) async throws -> Report {
        let duration: Double
        if let range { duration = range.length } else { duration = try await AVURLAsset(url: original).load(.duration).seconds }
        let offset = range?.start ?? 0
        let a = generator(original, maxDimension), b = generator(encoded, maxDimension)
        var values: [Double] = [], structural: [Double] = []
        for i in 0..<samples {
            try Task.checkCancellation()
            let x = duration * (Double(i) + 0.5) / Double(samples)
            let (ia, _) = try await a.image(at: CMTime(seconds: offset + x, preferredTimescale: 600))
            let (ib, _) = try await b.image(at: CMTime(seconds: x, preferredTimescale: 600))
            let w = ia.width, h = ia.height
            let la = luma(ia, w, h), lb = luma(ib, w, h)
            values.append(psnr(la, lb))
            structural.append(ssim(la, lb, width: w, height: h))
        }
        return Report(psnr: values, ssim: structural)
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
        return psnr(luma(a, w, h), luma(b, w, h))
    }

    static func psnr(_ la: [Float], _ lb: [Float]) -> Double {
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

    /// Mean SSIM (Wang et al. 2004) of two luma planes over 8×8 windows with stride 4,
    /// constants for 8-bit range. 1 = identical.
    static func ssim(_ a: [Float], _ b: [Float], width w: Int, height h: Int, window n: Int = 8, stride: Int = 4) -> Double {
        guard a.count == w * h, b.count == w * h, w >= n, h >= n else { return 0 }
        let c1: Double = (0.01 * 255) * (0.01 * 255), c2: Double = (0.03 * 255) * (0.03 * 255)
        let count = Double(n * n)
        var total = 0.0, windows = 0
        a.withUnsafeBufferPointer { pa in
            b.withUnsafeBufferPointer { pb in
                var y = 0
                while y + n <= h {
                    var x = 0
                    while x + n <= w {
                        var sa = 0.0, sb = 0.0, saa = 0.0, sbb = 0.0, sab = 0.0
                        for j in 0..<n {
                            let row = (y + j) * w + x
                            for i in 0..<n {
                                let va = Double(pa[row + i]), vb = Double(pb[row + i])
                                sa += va; sb += vb; saa += va * va; sbb += vb * vb; sab += va * vb
                            }
                        }
                        let ma = sa / count, mb = sb / count
                        let va = saa / count - ma * ma, vb = sbb / count - mb * mb, cov = sab / count - ma * mb
                        total += ((2 * ma * mb + c1) * (2 * cov + c2)) / ((ma * ma + mb * mb + c1) * (va + vb + c2))
                        windows += 1
                        x += stride
                    }
                    y += stride
                }
            }
        }
        return windows == 0 ? 0 : total / Double(windows)
    }
}
