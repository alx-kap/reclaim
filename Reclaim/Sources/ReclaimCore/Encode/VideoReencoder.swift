import AVFoundation
import Foundation
import VideoToolbox

/// Re-encodes a video file to HEVC at a target bitrate or constant quality (ARCHITECTURE.md → Video re-encoding).
/// Works on files only; it never touches Photos. Keeps: frame rate, orientation (transform),
/// color tags, 10-bit for HDR, audio as-is (passthrough), and container metadata (creation date,
/// location, make/model), timed metadata tracks with their associations, and Dolby Vision
/// per-frame metadata. Anything not carried is reported in `Result` so the replace engine can decide.
public enum VideoReencoder {
    public struct Settings: Sendable {
        /// How the hardware encoder spends bits.
        public enum RateControl: Sendable, Equatable {
            /// Fixed average video bits per second (`AVVideoAverageBitRateKey`).
            case averageBitrate(Double)
            /// VideoToolbox constant quality, 0…1 (`AVVideoQualityKey` = kVTCompressionPropertyKey_Quality);
            /// the encoder spends what each scene needs. Apple-silicon hardware encoders only.
            case constantQuality(Double)
        }
        public var rateControl: RateControl
        /// Refuse the result when it is larger than this fraction of the input.
        public var maximumOutputRatio: Double = 0.9
        /// Encode only this part (for previews). The output starts at time zero.
        public var timeRange: CMTimeRange?
        public init(videoBitrate: Double) { rateControl = .averageBitrate(videoBitrate) }
        public init(quality: Double) { rateControl = .constantQuality(quality) }

        /// Target bits per second, for average-bitrate settings.
        public var videoBitrate: Double? {
            if case .averageBitrate(let b) = rateControl { return b }
            return nil
        }

        /// Constant quality for a preset.
        public init(preset: ReencodeProfile.Preset) { self.init(quality: preset.quality) }

        /// Legacy fixed bitrate for this file's resolution and real frame rate (spike baseline only).
        public static func legacyBitrate(for info: VideoInfo) -> Settings {
            Settings(videoBitrate: BitrateTable.target(.init(width: info.width, height: info.height), fps: info.frameRate))
        }
    }

    public struct Result: Sendable {
        public var output: URL
        public var inputBytes: Int64
        public var outputBytes: Int64
        public var seconds: Double
        public var droppedTracks: [String]
        public var droppedDolbyVision: Bool
        public var ratio: Double { Double(outputBytes) / Double(max(inputBytes, 1)) }
    }

    public enum EncodeError: Error, Equatable {
        case notSupported(String)
        case notSmaller(ratio: Double)
        case readerFailed(String)
        case writerFailed(String)
    }

    /// Encodes `input` to `output` (.mov). `progress` gets 0…1. Deletes `output` on any failure.
    public static func encode(_ input: URL, to output: URL, settings: Settings,
                              progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> Result {
        let start = Date()
        let info = try await VideoInfo.probe(input)
        if info.isProRes { throw EncodeError.notSupported("ProRes") }
        if info.isLog { throw EncodeError.notSupported("Log") }

        let asset = AVURLAsset(url: input)
        let tracks = try await asset.load(.tracks)
        guard let videoTrack = tracks.first(where: { $0.mediaType == .video }) else { throw VideoInfo.ProbeError.noVideoTrack }
        let audioTracks = tracks.filter { $0.mediaType == .audio }
        let metadataTracks = tracks.filter { $0.mediaType == .metadata }
        // Timecode (`tmcd`, from cameras and editing apps): one sample for the whole clip.
        // Left out of time-range samples (previews), which are never checked for tracks.
        let timecodeTracks = settings.timeRange == nil ? tracks.filter { $0.mediaType == .timecode } : []
        let (natural, transform) = try await videoTrack.load(.naturalSize, .preferredTransform)
        let metadata = try await asset.load(.metadata)

        try? FileManager.default.removeItem(at: output)
        let reader = try AVAssetReader(asset: asset)
        if let range = settings.timeRange { reader.timeRange = range }
        let writer = try AVAssetWriter(outputURL: output, fileType: .mov)
        writer.metadata = metadata
        writer.shouldOptimizeForNetworkUse = false

        // Video: decode to 4:2:0 (10-bit for HDR), encode HEVC.
        let tenBit = info.isHDR || (info.bitsPerComponent ?? 8) > 8
        let pixelFormat = tenBit ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        let videoOut = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: pixelFormat,
        ])
        videoOut.alwaysCopiesSampleData = false
        var color: [String: Any] = [:]
        if let p = info.colorPrimaries { color[AVVideoColorPrimariesKey] = p }
        if let t = info.transferFunction { color[AVVideoTransferFunctionKey] = t }
        if let m = info.yCbCrMatrix { color[AVVideoYCbCrMatrixKey] = m }
        var compression: [String: Any] = [
            AVVideoExpectedSourceFrameRateKey: max(1, Int(info.frameRate.rounded())),
            AVVideoProfileLevelKey: tenBit ? (kVTProfileLevel_HEVC_Main10_AutoLevel as String)
                                           : (kVTProfileLevel_HEVC_Main_AutoLevel as String),
            AVVideoAllowFrameReorderingKey: true,
        ]
        if info.hasDolbyVision {
            // Carry the per-frame Dolby Vision metadata the decoder attaches to each frame.
            compression[kVTCompressionPropertyKey_PreserveDynamicHDRMetadata as String] = true
            compression[kVTCompressionPropertyKey_HDRMetadataInsertionMode as String] = kVTHDRMetadataInsertionMode_Auto as String
        }
        switch settings.rateControl {
        case .averageBitrate(let b): compression[AVVideoAverageBitRateKey] = Int(b)
        case .constantQuality(let q): compression[AVVideoQualityKey] = max(0, min(1, q))
        }
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.hevc,
            AVVideoWidthKey: Int(natural.width),
            AVVideoHeightKey: Int(natural.height),
            AVVideoCompressionPropertiesKey: compression,
        ]
        if color.count == 3 { videoSettings[AVVideoColorPropertiesKey] = color }
        let videoIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        videoIn.transform = transform
        videoIn.expectsMediaDataInRealTime = false

        guard writer.canApply(outputSettings: videoSettings, forMediaType: .video) else {
            throw EncodeError.notSupported("encoder settings \(settings.rateControl)")
        }
        guard reader.canAdd(videoOut), writer.canAdd(videoIn) else { throw EncodeError.notSupported("video track") }
        reader.add(videoOut)
        writer.add(videoIn)

        // Audio: passthrough.
        var pairs: [(AVAssetReaderOutput, AVAssetWriterInput)] = [(videoOut, videoIn)]
        for track in audioTracks {
            let hint = try await track.load(.formatDescriptions).first
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let inp = AVAssetWriterInput(mediaType: .audio, outputSettings: nil, sourceFormatHint: hint)
            inp.expectsMediaDataInRealTime = false
            guard reader.canAdd(out), writer.canAdd(inp) else { continue }
            reader.add(out)
            writer.add(inp)
            pairs.append((out, inp))
        }

        // Timed metadata (orientation changes, detected faces, live-photo-info, scene illuminance,
        // segments): passthrough, keeping the track associations to the video track.
        let carried: Set<AVMediaType> = [.audio, .metadata, .timecode]
        var dropped = tracks.filter { $0 != videoTrack && !carried.contains($0.mediaType) }
            .map(\.mediaType.rawValue)
        for track in metadataTracks {
            let hint = try await track.load(.formatDescriptions).first
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let inp = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: hint)
            inp.expectsMediaDataInRealTime = false
            guard reader.canAdd(out), writer.canAdd(inp) else { dropped.append(track.mediaType.rawValue); continue }
            reader.add(out)
            writer.add(inp)
            for type in try await track.load(.availableTrackAssociationTypes) {
                let targets = try await track.loadAssociatedTracks(ofType: type)
                if targets.contains(where: { $0.trackID == videoTrack.trackID }),
                   inp.canAddTrackAssociation(withTrackOf: videoIn, type: type.rawValue) {
                    inp.addTrackAssociation(withTrackOf: videoIn, type: type.rawValue)
                }
            }
            pairs.append((out, inp))
        }

        // Timecode: passthrough, and the video track points at it again (`tmcd` association).
        let videoTimecodes = Set(try await videoTrack.loadAssociatedTracks(ofType: .timecode).map(\.trackID))
        for track in timecodeTracks {
            let hint = try await track.load(.formatDescriptions).first
            let out = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let inp = AVAssetWriterInput(mediaType: .timecode, outputSettings: nil, sourceFormatHint: hint)
            inp.expectsMediaDataInRealTime = false
            guard reader.canAdd(out), writer.canAdd(inp) else { dropped.append(track.mediaType.rawValue); continue }
            reader.add(out)
            writer.add(inp)
            let type = AVAssetTrack.AssociationType.timecode.rawValue
            if videoTimecodes.contains(track.trackID), videoIn.canAddTrackAssociation(withTrackOf: inp, type: type) {
                videoIn.addTrackAssociation(withTrackOf: inp, type: type)
            }
            pairs.append((out, inp))
        }

        guard reader.startReading() else { throw EncodeError.readerFailed(reader.error.map { "\($0)" } ?? "start") }
        guard writer.startWriting() else { throw EncodeError.writerFailed(writer.error.map { "\($0)" } ?? "start") }
        writer.startSession(atSourceTime: settings.timeRange?.start ?? .zero)

        let cancelled = Flag()
        let duration = max(settings.timeRange?.duration.seconds ?? info.duration, 0.001)
        let startSeconds = settings.timeRange?.start.seconds ?? 0
        do {
            try await withTaskCancellationHandler {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for (i, (out, inp)) in pairs.enumerated() {
                        group.addTask {
                            await pump(out, into: inp, queue: DispatchQueue(label: "reclaim.encode.\(i)"), cancelled: cancelled) { t in
                                if i == 0 { progress(min(1, max(0, t - startSeconds) / duration)) }
                            }
                        }
                    }
                    try await group.waitForAll()
                }
            } onCancel: {
                cancelled.set()
            }
            if cancelled.isSet || Task.isCancelled { throw CancellationError() }
            if reader.status == .failed { throw EncodeError.readerFailed(reader.error.map { "\($0)" } ?? "unknown") }
            await writer.finishWriting()
            if writer.status != .completed { throw EncodeError.writerFailed(writer.error.map { "\($0)" } ?? "\(writer.status.rawValue)") }
        } catch {
            reader.cancelReading()
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: output)
            throw error
        }

        let outBytes = (try FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.int64Value ?? 0
        let outInfo = try? await VideoInfo.probe(output)
        let result = Result(output: output, inputBytes: info.fileBytes, outputBytes: outBytes,
                            seconds: Date().timeIntervalSince(start), droppedTracks: dropped,
                            droppedDolbyVision: info.hasDolbyVision && !(outInfo?.hasDolbyVision ?? false))
        if result.ratio > settings.maximumOutputRatio {
            try? FileManager.default.removeItem(at: output)
            throw EncodeError.notSmaller(ratio: result.ratio)
        }
        return result
    }

    /// Copies samples from a reader output into a writer input until the output is drained,
    /// the writer refuses a sample, or the encode is cancelled; then marks the input finished.
    private static func pump(_ out: AVAssetReaderOutput, into inp: AVAssetWriterInput, queue: DispatchQueue,
                             cancelled: Flag, time: @escaping @Sendable (Double) -> Void) async {
        let box = UncheckedBox((out, inp))
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let done = Flag()
            box.value.1.requestMediaDataWhenReady(on: queue) {
                let (out, inp) = box.value
                func finish() {
                    guard !done.isSet else { return }
                    done.set()
                    inp.markAsFinished()
                    c.resume()
                }
                while inp.isReadyForMoreMediaData {
                    if cancelled.isSet { return finish() }
                    guard let sample = out.copyNextSampleBuffer() else { return finish() }  // drained or reader failed
                    time(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
                    if !inp.append(sample) { return finish() }                               // writer failed
                }
                // Not ready for more: AVFoundation calls this block again later.
            }
        }
    }

    final class Flag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    final class UncheckedBox<T>: @unchecked Sendable {
        let value: T
        init(_ v: T) { value = v }
    }
}
