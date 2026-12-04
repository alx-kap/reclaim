import AVFoundation
import CoreMedia
import Foundation

/// What a video file contains, read with AVFoundation. Facts PhotoKit doesn't give us
/// (frame rate, codec, HDR), needed to pick a target bitrate and to skip unsupported files.
public struct VideoInfo: Sendable, Equatable {
    public var codec: String            // FourCC, e.g. "hvc1", "avc1", "apcn"
    public var width: Int               // after the track's transform (display orientation)
    public var height: Int
    public var frameRate: Double
    public var duration: Double
    public var videoBitrate: Double     // estimatedDataRate of the video track, bits/s
    public var fileBytes: Int64
    public var colorPrimaries: String?
    public var transferFunction: String?
    public var yCbCrMatrix: String?
    public var bitsPerComponent: Int?
    public var hasDolbyVision: Bool
    public var audioCodecs: [String]
    /// Media types of tracks other than the first video track and the audio tracks
    /// (e.g. "meta" for timed metadata such as location or Live Photo still-image time).
    public var otherTracks: [String]

    public var isHDR: Bool {
        guard let t = transferFunction else { return false }
        return t == (kCVImageBufferTransferFunction_ITU_R_2100_HLG as String)
            || t == (kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String)
    }

    public static let proResCodecs: Set<String> = ["apcn", "apch", "apcs", "apco", "ap4h", "ap4x", "aprn", "aprh"]
    public var isProRes: Bool { Self.proResCodecs.contains(codec) }
    public var isLog: Bool { transferFunction?.localizedCaseInsensitiveContains("log") ?? false }

    public static func fourCC(_ code: FourCharCode) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((code >> $0) & 0xFF) }
        return String(bytes: bytes, encoding: .ascii)?.trimmingCharacters(in: .whitespaces) ?? "\(code)"
    }

    public enum ProbeError: Error { case noVideoTrack, noFormatDescription }

    public static func probe(_ url: URL) async throws -> VideoInfo {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.load(.tracks)
        guard let video = tracks.first(where: { $0.mediaType == .video }) else { throw ProbeError.noVideoTrack }
        let (formats, natural, transform, fps, rate) = try await video.load(
            .formatDescriptions, .naturalSize, .preferredTransform, .nominalFrameRate, .estimatedDataRate)
        guard let fd = formats.first else { throw ProbeError.noFormatDescription }
        let shown = natural.applying(transform)
        let ext = CMFormatDescriptionGetExtensions(fd) as? [String: Any] ?? [:]
        let atoms = ext[kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms as String] as? [String: Any] ?? [:]
        let duration = try await asset.load(.duration).seconds

        var audioCodecs: [String] = []
        var others: [String] = []
        for t in tracks where t != video {
            if t.mediaType == .audio {
                let f = try await t.load(.formatDescriptions)
                audioCodecs.append(f.first.map { fourCC(CMFormatDescriptionGetMediaSubType($0)) } ?? "?")
            } else {
                others.append(t.mediaType.rawValue)
            }
        }
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        return VideoInfo(
            codec: fourCC(CMFormatDescriptionGetMediaSubType(fd)),
            width: Int(abs(shown.width).rounded()), height: Int(abs(shown.height).rounded()),
            frameRate: Double(fps), duration: duration, videoBitrate: Double(rate), fileBytes: bytes,
            colorPrimaries: ext[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String,
            transferFunction: ext[kCMFormatDescriptionExtension_TransferFunction as String] as? String,
            yCbCrMatrix: ext[kCMFormatDescriptionExtension_YCbCrMatrix as String] as? String,
            bitsPerComponent: ext[kCMFormatDescriptionExtension_BitsPerComponent as String] as? Int,
            hasDolbyVision: atoms.keys.contains { $0 == "dvcC" || $0 == "dvvC" || $0 == "dvwC" },
            audioCodecs: audioCodecs, otherTracks: others)
    }
}
