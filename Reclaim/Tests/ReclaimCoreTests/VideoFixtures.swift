import AVFoundation
import CoreVideo
import Foundation
@testable import ReclaimCore

/// Synthetic test videos: a moving gradient, optional AAC sine audio, a creation date,
/// a location and a 90° rotation. No real media.
enum VideoFixtures {
    static let creationDate = "2021-06-01T12:34:56+0000"
    static let location = "+48.8584+002.2945/"
    static let timedMetadataIdentifier = "mdta/com.example.reclaim.test"

    static func make(at url: URL, seconds: Double = 1, fps: Int32 = 30, width: Int = 640, height: Int = 360,
                     bitrate: Int = 20_000_000, audio: Bool = true, timedMetadata: Bool = false,
                     timecode: Bool = false) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        func item(_ key: AVMetadataKey, _ value: String) -> AVMetadataItem {
            let m = AVMutableMetadataItem()
            m.keySpace = .quickTimeMetadata
            m.key = key.rawValue as NSString
            m.value = value as NSString
            return m
        }
        writer.metadata = [item(.quickTimeMetadataKeyCreationDate, creationDate),
                           item(.quickTimeMetadataKeyLocationISO6709, location)]
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate],
        ])
        video.transform = CGAffineTransform(rotationAngle: .pi / 2)
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(video)
        var audioInput: AVAssetWriterInput?
        if audio {
            let a = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
            ])
            a.expectsMediaDataInRealTime = false
            writer.add(a)
            audioInput = a
        }
        // Optional timed metadata track (like an iPhone's orientation track), described as
        // the video track's content (`cdsc`).
        var metadataAdaptor: AVAssetWriterInputMetadataAdaptor?
        if timedMetadata {
            let spec: [String: Any] = [
                kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: Self.timedMetadataIdentifier,
                kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: kCMMetadataBaseDataType_UTF8 as String,
            ]
            var fd: CMFormatDescription?
            CMMetadataFormatDescriptionCreateWithMetadataSpecifications(allocator: nil, metadataType: kCMMetadataFormatType_Boxed,
                                                                        metadataSpecifications: [spec] as CFArray, formatDescriptionOut: &fd)
            let m = AVAssetWriterInput(mediaType: .metadata, outputSettings: nil, sourceFormatHint: fd)
            m.expectsMediaDataInRealTime = false
            m.addTrackAssociation(withTrackOf: video, type: AVAssetTrack.AssociationType.metadataReferent.rawValue)
            writer.add(m)
            metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: m)
        }
        // Optional timecode track (`tmcd`, like a camera or editing app writes), referenced by
        // the video track: one sample holding the start frame number, lasting the whole clip.
        var timecodeInput: AVAssetWriterInput?
        var timecodeSample: CMSampleBuffer?
        if timecode {
            var fd: CMTimeCodeFormatDescription?
            CMTimeCodeFormatDescriptionCreate(allocator: nil, timeCodeFormatType: kCMTimeCodeFormatType_TimeCode32,
                                              frameDuration: CMTime(value: 1, timescale: fps), frameQuanta: UInt32(fps),
                                              flags: kCMTimeCodeFlag_24HourMax, extensions: nil, formatDescriptionOut: &fd)
            let t = AVAssetWriterInput(mediaType: .timecode, outputSettings: nil, sourceFormatHint: fd)
            t.expectsMediaDataInRealTime = false
            writer.add(t)
            video.addTrackAssociation(withTrackOf: t, type: AVAssetTrack.AssociationType.timecode.rawValue)
            timecodeInput = t
            var frame = Int32(3_600 * Int(fps)).bigEndian            // 01:00:00:00
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: 4, blockAllocator: nil,
                                               customBlockSource: nil, offsetToData: 0, dataLength: 4, flags: 0, blockBufferOut: &block)
            CMBlockBufferReplaceDataBytes(with: &frame, blockBuffer: block!, offsetIntoDestination: 0, dataLength: 4)
            var timing = CMSampleTimingInfo(duration: CMTime(seconds: seconds, preferredTimescale: fps),
                                            presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
            var size = 4
            CMSampleBufferCreate(allocator: nil, dataBuffer: block!, dataReady: true, makeDataReadyCallback: nil, refcon: nil,
                                 formatDescription: fd!, sampleCount: 1, sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                 sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &timecodeSample)
        }
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        // Audio sample buffers (1024-sample chunks), appended interleaved with the video:
        // AVAssetWriter stops accepting one track when the other falls too far behind.
        var audioBuffers: [CMSampleBuffer] = []
        if audioInput != nil {
            let rate = 44_100.0
            let total = Int(seconds * rate)
            var asbd = AudioStreamBasicDescription(mSampleRate: rate, mFormatID: kAudioFormatLinearPCM,
                                                   mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                                                   mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2,
                                                   mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
            var fmt: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                           magicCookie: nil, extensions: nil, formatDescriptionOut: &fmt)
            var offset = 0
            while offset < total {
                let n = min(1_024, total - offset)
                var samples = (0..<n).map { Int16(sin(Double(offset + $0) * 2 * .pi * 440 / rate) * 8_000) }
                var block: CMBlockBuffer?
                CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: n * 2, blockAllocator: nil,
                                                   customBlockSource: nil, offsetToData: 0, dataLength: n * 2, flags: 0, blockBufferOut: &block)
                samples.withUnsafeMutableBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: n * 2) }
                var sb: CMSampleBuffer?
                CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: block!, formatDescription: fmt!,
                                                                     sampleCount: n, presentationTimeStamp: CMTime(value: CMTimeValue(offset), timescale: Int32(rate)),
                                                                     packetDescriptions: nil, sampleBufferOut: &sb)
                audioBuffers.append(sb!)
                offset += n
            }
        }
        // Each track is pulled by the writer on its own queue (the standard pattern), so the
        // writer can interleave audio and video itself.
        let frames = Int(seconds * Double(fps))
        let pool = adaptor.pixelBufferPool!
        let videoBox = Box((video, adaptor, pool))
        let audioBox = Box((audioInput, audioBuffers))
        let metadataBox = Box(metadataAdaptor)
        let timecodeBox = Box((timecodeInput, timecodeSample))
        await withTaskGroup(of: Void.self) { group in
            group.addTask {
                let (input, sample) = timecodeBox.value
                guard let input, let sample else { return }
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    var done = false
                    input.requestMediaDataWhenReady(on: DispatchQueue(label: "fixture.timecode")) {
                        guard !done, input.isReadyForMoreMediaData else { return }
                        done = true
                        input.append(sample)
                        input.markAsFinished()
                        c.resume()
                    }
                }
            }
            group.addTask {
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    var i = 0
                    var done = false
                    let (video, adaptor, pool) = videoBox.value
                    video.requestMediaDataWhenReady(on: DispatchQueue(label: "fixture.video")) {
                        while video.isReadyForMoreMediaData && i < frames {
                            adaptor.append(Self.frame(i, pool: pool, width: width, height: height),
                                           withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
                            i += 1
                        }
                        if i >= frames && !done { done = true; video.markAsFinished(); c.resume() }
                    }
                }
            }
            group.addTask {
                let (audio, buffers) = audioBox.value
                guard let audio else { return }
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    var n = 0
                    var done = false
                    audio.requestMediaDataWhenReady(on: DispatchQueue(label: "fixture.audio")) {
                        while audio.isReadyForMoreMediaData && n < buffers.count {
                            audio.append(buffers[n])
                            n += 1
                        }
                        if n >= buffers.count && !done { done = true; audio.markAsFinished(); c.resume() }
                    }
                }
            }
            group.addTask {
                guard let adaptor = metadataBox.value else { return }
                let groups = Int(seconds * 2)
                await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                    var n = 0
                    var done = false
                    adaptor.assetWriterInput.requestMediaDataWhenReady(on: DispatchQueue(label: "fixture.metadata")) {
                        while adaptor.assetWriterInput.isReadyForMoreMediaData && n < groups {
                            let item = AVMutableMetadataItem()
                            item.identifier = AVMetadataIdentifier(rawValue: Self.timedMetadataIdentifier)
                            item.dataType = kCMMetadataBaseDataType_UTF8 as String
                            item.value = "group \(n)" as NSString
                            let range = CMTimeRange(start: CMTime(value: CMTimeValue(n), timescale: 2), duration: CMTime(value: 1, timescale: 2))
                            adaptor.append(AVTimedMetadataGroup(items: [item], timeRange: range))
                            n += 1
                        }
                        if n >= groups && !done { done = true; adaptor.assetWriterInput.markAsFinished(); c.resume() }
                    }
                }
            }
        }
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    static func frame(_ i: Int, pool: CVPixelBufferPool, width: Int, height: Int) -> CVPixelBuffer {
        var pb: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pb)
        let buffer = pb!
        CVPixelBufferLockBaseAddress(buffer, [])
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let p = base + y * stride + x * 4
                p[0] = UInt8((x + i * 4) & 0xFF)          // B
                p[1] = UInt8((y * 2 + i * 3) & 0xFF)      // G
                p[2] = UInt8(((x ^ y) + i * 7) & 0xFF)    // R: noisy pattern, hard to compress
                p[3] = 255
            }
        }
        CVPixelBufferUnlockBaseAddress(buffer, [])
        return buffer
    }

    final class Box<T>: @unchecked Sendable {
        let value: T
        init(_ v: T) { value = v }
    }

    static func tempDir() throws -> URL {
        let d = FileManager.default.temporaryDirectory.appending(path: "reclaim-video-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
}
