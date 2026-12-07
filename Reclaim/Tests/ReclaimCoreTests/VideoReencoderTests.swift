import AVFoundation
import Foundation
import Testing
@testable import ReclaimCore

private func metadataValue(_ url: URL, _ key: AVMetadataKey) async throws -> String? {
    let items = try await AVURLAsset(url: url).load(.metadata)
    for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: AVMetadataItem.identifier(forKey: key, keySpace: .quickTimeMetadata)!) {
        if let s = try await item.load(.stringValue) { return s }
    }
    return nil
}

@Test func probesSyntheticVideo() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov")
    try await VideoFixtures.make(at: src)
    let info = try await VideoInfo.probe(src)
    #expect(info.codec == "avc1")
    #expect(info.width == 360 && info.height == 640)      // rotated 90°
    #expect(abs(info.frameRate - 30) < 0.5)
    #expect(abs(info.duration - 1) < 0.1)
    #expect(info.audioCodecs == ["aac"])
    #expect(!info.isHDR && !info.isProRes && !info.hasDolbyVision)
    #expect(info.fileBytes > 0)
}

@Test func reencodesToSmallerHEVCKeepingAudioRotationAndMetadata() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "out.mov")
    try await VideoFixtures.make(at: src, seconds: 2)
    let result = try await VideoReencoder.encode(src, to: out, settings: .init(videoBitrate: 1_000_000))
    #expect(result.outputBytes < result.inputBytes)
    #expect(result.ratio <= 0.9)
    let a = try await VideoInfo.probe(src), b = try await VideoInfo.probe(out)
    #expect(b.codec == "hvc1")
    #expect(b.width == a.width && b.height == a.height)   // orientation kept
    #expect(abs(b.duration - a.duration) < 0.1)
    #expect(abs(b.frameRate - a.frameRate) < 0.5)
    #expect(b.audioCodecs == ["aac"])                      // audio passed through
    #expect(try await metadataValue(out, .quickTimeMetadataKeyCreationDate) == VideoFixtures.creationDate)
    #expect(try await metadataValue(out, .quickTimeMetadataKeyLocationISO6709) == VideoFixtures.location)
    let q = try await VideoQuality.compare(src, out, samples: 4)
    #expect(q.psnr.count == 4)
    #expect(q.minimum > 20)
    let png = dir.appending(path: "compare.png")
    try await VideoQuality.sideBySide(src, out, to: png)
    #expect(FileManager.default.fileExists(atPath: png.path))
}

@Test func identicalFilesScoreMaximumPSNR() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov")
    try await VideoFixtures.make(at: src, audio: false)
    let q = try await VideoQuality.compare(src, src, samples: 3)
    #expect(q.minimum == 99)
}

@Test func refusesOutputThatIsNotSmaller() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "out.mov")
    try await VideoFixtures.make(at: src, bitrate: 500_000, audio: false)
    await #expect(throws: VideoReencoder.EncodeError.self) {
        _ = try await VideoReencoder.encode(src, to: out, settings: .init(videoBitrate: 50_000_000))
    }
    #expect(!FileManager.default.fileExists(atPath: out.path))
}

@Test func cancellationRemovesPartialOutput() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "out.mov")
    try await VideoFixtures.make(at: src, seconds: 4, width: 1280, height: 720, audio: true)
    let task = Task { try await VideoReencoder.encode(src, to: out, settings: .init(videoBitrate: 2_000_000)) }
    try await Task.sleep(for: .milliseconds(50))
    task.cancel()
    await #expect(throws: CancellationError.self) { _ = try await task.value }
    #expect(!FileManager.default.fileExists(atPath: out.path))
}

@Test func presetsUseConstantQuality() {
    #expect(VideoReencoder.Settings(preset: .small).rateControl == .constantQuality(0.45))
    #expect(VideoReencoder.Settings(preset: .balanced).rateControl == .constantQuality(0.50))
    #expect(VideoReencoder.Settings(preset: .high).rateControl == .constantQuality(0.55))
    #expect(VideoReencoder.Settings(preset: .balanced).videoBitrate == nil)
}

@Test func legacyBitrateUsesRealFrameRate() {
    var info = VideoInfo(codec: "hvc1", width: 3840, height: 2160, frameRate: 29.97, duration: 10, videoBitrate: 40e6,
                         fileBytes: 0, colorPrimaries: nil, transferFunction: nil, yCbCrMatrix: nil, bitsPerComponent: nil,
                         hasDolbyVision: false, audioCodecs: [], otherTracks: [])
    #expect(VideoReencoder.Settings.legacyBitrate(for: info).videoBitrate == 12_000_000)
    info.frameRate = 59.94
    #expect(VideoReencoder.Settings.legacyBitrate(for: info).videoBitrate == 18_000_000)
}

@Test func constantQualityEncodesAndHigherQualityIsLarger() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov")
    try await VideoFixtures.make(at: src, seconds: 2)
    var low = VideoReencoder.Settings(quality: 0.3), high = VideoReencoder.Settings(quality: 0.9)
    low.maximumOutputRatio = 100; high.maximumOutputRatio = 100
    let a = try await VideoReencoder.encode(src, to: dir.appending(path: "low.mov"), settings: low)
    let b = try await VideoReencoder.encode(src, to: dir.appending(path: "high.mov"), settings: high)
    #expect(try await VideoInfo.probe(a.output).codec == "hvc1")
    #expect(b.outputBytes > a.outputBytes)
}

@Test func ssimIsOneForIdenticalAndLowerForNoise() {
    let w = 64, h = 48
    let a = (0..<(w * h)).map { Float(($0 % w) * 3 % 256) }
    var rng = SystemRandomNumberGenerator()
    let b = a.map { max(0, min(255, $0 + Float(Int.random(in: -40...40, using: &rng)))) }
    #expect(abs(VideoQuality.ssim(a, a, width: w, height: h) - 1) < 1e-9)
    let noisy = VideoQuality.ssim(a, b, width: w, height: h)
    #expect(noisy < 0.95 && noisy > 0)
}

@Test func timedMetadataTrackIsCarriedWithItsAssociation() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "out.mov")
    try await VideoFixtures.make(at: src, seconds: 2, timedMetadata: true)
    let result = try await VideoReencoder.encode(src, to: out, settings: .init(preset: .balanced))
    #expect(result.droppedTracks.isEmpty)
    #expect(!result.droppedDolbyVision)

    let asset = AVURLAsset(url: out)
    let meta = try await asset.loadTracks(withMediaType: .metadata)
    #expect(meta.count == 1)
    let track = try #require(meta.first)
    let fd = try #require(try await track.load(.formatDescriptions).first)
    #expect((CMMetadataFormatDescriptionGetIdentifiers(fd) as? [String]) == [VideoFixtures.timedMetadataIdentifier])
    let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
    let referents = try await track.loadAssociatedTracks(ofType: .metadataReferent)
    #expect(referents.map(\.trackID) == [video.trackID])

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
    let groups = AVAssetReaderOutputMetadataAdaptor(assetReaderTrackOutput: output)
    reader.add(output)
    reader.startReading()
    var values: [String] = []
    while let g = groups.nextTimedMetadataGroup() {
        for item in g.items { if let v = try await item.load(.stringValue) { values.append(v) } }
    }
    #expect(values == ["group 0", "group 1", "group 2", "group 3"])
}

/// Camera and editing-app clips carry a timecode track (`tmcd`) that the video track points at;
/// it used to be dropped, which the replace engine's file check refuses.
@Test func timecodeTrackIsCarriedWithItsAssociation() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "out.mov")
    try await VideoFixtures.make(at: src, seconds: 2, timecode: true)
    #expect(try await AVURLAsset(url: src).loadTracks(withMediaType: .timecode).count == 1)
    let result = try await VideoReencoder.encode(src, to: out, settings: .init(preset: .balanced))
    #expect(result.droppedTracks.isEmpty)

    let asset = AVURLAsset(url: out)
    let timecode = try #require(try await asset.loadTracks(withMediaType: .timecode).first)
    let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
    #expect(try await video.loadAssociatedTracks(ofType: .timecode).map(\.trackID) == [timecode.trackID])

    let reader = try AVAssetReader(asset: asset)
    let output = AVAssetReaderTrackOutput(track: timecode, outputSettings: nil)
    reader.add(output)
    reader.startReading()
    var block: CMBlockBuffer?
    while block == nil, let sample = output.copyNextSampleBuffer() { block = CMSampleBufferGetDataBuffer(sample) }
    let data = try #require(block)
    var frame: Int32 = 0
    CMBlockBufferCopyDataBytes(data, atOffset: 0, dataLength: 4, destination: &frame)
    #expect(Int32(bigEndian: frame) == 3_600 * 30)
}

/// A preview sample of a clip with timecode encodes fine (timecode is left out of samples).
@Test func timeRangeWithTimecodeEncodes() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "clip.mov")
    try await VideoFixtures.make(at: src, seconds: 3, timecode: true)
    var s = VideoReencoder.Settings(preset: .balanced)
    s.maximumOutputRatio = 100
    s.timeRange = CMTimeRange(start: CMTime(seconds: 1, preferredTimescale: 600), duration: CMTime(seconds: 1, preferredTimescale: 600))
    let result = try await VideoReencoder.encode(src, to: out, settings: s)
    #expect(result.droppedTracks.isEmpty)
}

@Test func timeRangeEncodesOnlyThatPart() async throws {
    let dir = try VideoFixtures.tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let src = dir.appending(path: "src.mov"), out = dir.appending(path: "clip.mov")
    try await VideoFixtures.make(at: src, seconds: 3, timedMetadata: true)
    var s = VideoReencoder.Settings(preset: .balanced)
    s.maximumOutputRatio = 100
    s.timeRange = CMTimeRange(start: CMTime(seconds: 1, preferredTimescale: 600), duration: CMTime(seconds: 1, preferredTimescale: 600))
    _ = try await VideoReencoder.encode(src, to: out, settings: s)
    let d = try await AVURLAsset(url: out).load(.duration).seconds
    #expect(abs(d - 1) < 0.15)
}
