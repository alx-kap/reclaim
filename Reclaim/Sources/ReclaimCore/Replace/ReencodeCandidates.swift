import AVFoundation
import Foundation
import Photos

/// One video the Shrink Videos screen can offer, read live from Photos.
public struct VideoCandidate: Sendable, Identifiable, Hashable {
    public var id: String                  // PHAsset localIdentifier
    public var creationDate: Date?
    public var duration: Double
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var bytes: Int64
    public var isFavorite: Bool
    public var albumCount: Int
    public var hasLocation: Bool
    public var filename: String
    /// Why it can't be re-encoded; nil when it can.
    public var excludedBecause: String?
    /// User albums besides Reclaim's own test and trial albums (every candidate is in one of those).
    public var otherAlbumCount: Int = 0

    public var resolution: ReencodeProfile.Resolution { .init(width: pixelWidth, height: pixelHeight) }

    /// Library-wide estimate from measured ratios; a preview gives a better one.
    public func estimatedBytes(_ preset: ReencodeProfile.Preset) -> Int64? {
        preset.expectedRatio(resolution).map { Int64(Double(bytes) * $0) }
    }
}

public enum ReencodeCandidates {
    /// Where candidates come from: the guarded test set and the author's trial album
    /// (CLAUDE.md → Safety rules), or every video in the library in release builds
    /// (`TestSetGuard.isLifted`).
    public enum Scope: Sendable { case testSet, library }

    public static var defaultScope: Scope { TestSetGuard.isLifted ? .library : .testSet }

    /// Videos in scope, newest first. Items Reclaim already re-encoded are excluded.
    /// The library scope leaves out videos at 720p or lower, which are never worth shrinking.
    public static func load(scope: Scope = defaultScope, journal: ReplaceJournal, registry: TestSetRegistry = .init()) throws -> [VideoCandidate] {
        let replacements = Set(try journal.items().compactMap(\.newID))
        var members: [PHAsset] = []
        var seen = Set<String>()
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        switch scope {
        case .library:
            PHAsset.fetchAssets(with: .video, options: opts).enumerateObjects { a, _, _ in
                guard ReencodeProfile.Resolution(width: a.pixelWidth, height: a.pixelHeight).isSupported else { return }
                if seen.insert(a.localIdentifier).inserted { members.append(a) }
            }
        case .testSet:
            members = try testSetMembers(registry: registry, options: opts)
        }
        let engine = ReplaceEngine(journal: journal, registry: registry)
        return members.map { a in
            let video = PHAssetResource.assetResources(for: a).first { $0.type == .video }
            let reason = replacements.contains(a.localIdentifier) ? "Already shrunk by Reclaim" : engine.skipReason(a).map(Self.title)
            return VideoCandidate(
                id: a.localIdentifier, creationDate: a.creationDate, duration: a.duration,
                pixelWidth: a.pixelWidth, pixelHeight: a.pixelHeight,
                bytes: video.flatMap { ResourceSize.bytes(of: $0) } ?? 0, isFavorite: a.isFavorite,
                albumCount: ReplaceEngine.userAlbumIDs(a).count, hasLocation: a.location != nil,
                filename: video?.originalFilename ?? "", excludedBecause: reason,
                otherAlbumCount: otherAlbums(a))
        }
    }

    private static func testSetMembers(registry: TestSetRegistry, options opts: PHFetchOptions) throws -> [PHAsset] {
        let registered = Set(try registry.load().map(\.localIdentifier))
        var members: [PHAsset] = []
        var seen = Set<String>()
        for album in TestSetGuard.userAlbums(titled: TestSetGuard.albumTitle) {
            PHAsset.fetchAssets(in: album, options: opts).enumerateObjects { a, _, _ in
                if registered.contains(a.localIdentifier), seen.insert(a.localIdentifier).inserted { members.append(a) }
            }
        }
        // The author's trial album: every video in it (they chose them), plus our replacements.
        for album in TestSetGuard.userAlbums(titled: TestSetGuard.trialAlbumTitle) {
            PHAsset.fetchAssets(in: album, options: opts).enumerateObjects { a, _, _ in
                if a.mediaType == .video, seen.insert(a.localIdentifier).inserted { members.append(a) }
            }
        }
        return members
    }

    /// What starts selected. CLAUDE.md → Safety rules: favorites and items in the person's own
    /// albums may be offered, never pre-checked. (Hidden items aren't visible to PhotoKit and
    /// edited ones are excluded by the engine.)
    public static func preselected(_ candidates: [VideoCandidate]) -> Set<String> {
        Set(candidates.filter { $0.excludedBecause == nil && !$0.isFavorite && $0.otherAlbumCount == 0 }.map(\.id))
    }

    private static func otherAlbums(_ a: PHAsset) -> Int {
        var n = 0
        PHAssetCollection.fetchAssetCollectionsContaining(a, with: .album, options: nil).enumerateObjects { c, _, _ in
            guard c.assetCollectionSubtype == .albumRegular else { return }
            if c.localizedTitle != TestSetGuard.albumTitle && c.localizedTitle != TestSetGuard.trialAlbumTitle { n += 1 }
        }
        return n
    }

    /// User-facing wording for engine skip reasons.
    static func title(_ reason: String) -> String {
        switch reason {
        case "slo-mo": "Slow motion"
        case "Cinematic": "Cinematic mode"
        case "spatial": "Spatial video"
        case "edited": "Edited in Photos"
        case "720p or lower": "720p or lower"
        case "not in your own library": "Not in your library"
        case "in a shared album": "In a shared album"
        default: reason.prefix(1).uppercased() + reason.dropFirst()
        }
    }
}

/// A short sample encode, so the user can compare quality and see a real size estimate
/// before committing. Read-only for Photos: the original is copied to the cache.
public enum ReencodePreview {
    public struct Result: Sendable {
        public var original: URL
        public var encoded: URL
        public var start: Double              // where the sample starts in the original
        public var length: Double
        /// Encoded sample size relative to the same span of the original.
        public var ratio: Double
        public var psnr: Double
        public var ssim: Double
    }

    static var root: URL { ReclaimPaths.work.appending(path: "preview") }

    static func directory(_ id: String) -> URL { root.appending(path: id.replacingOccurrences(of: "/", with: "_")) }

    /// The original a preview already downloaded, if it is complete (same name and size).
    public static func cachedOriginal(id: String, filename: String, bytes: Int64) -> URL? {
        let url = directory(id).appending(path: filename)
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        return size == bytes && bytes > 0 ? url : nil
    }

    /// Encodes `seconds` from the middle of the video. Reuses a downloaded original.
    public static func make(id: String, preset: ReencodeProfile.Preset, seconds: Double = 10,
                            progress: @escaping @Sendable (String, Double?) -> Void = { _, _ in }) async throws -> Result {
        let dir = directory(id)
        let existing = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?
            .first { !$0.lastPathComponent.hasPrefix("preview-") }
        let original: URL
        if let existing { original = existing } else {
            progress("Downloading the original", nil)
            original = try await OriginalDownloader.downloadVideo(localIdentifier: id, to: dir) { progress("Downloading the original", $0) }
        }
        let info = try await VideoInfo.probe(original)
        let length = min(seconds, info.duration)
        let start = max(0, (info.duration - length) / 2)
        let out = dir.appending(path: "preview-\(preset.rawValue).mov")
        var settings = VideoReencoder.Settings(preset: preset)
        settings.maximumOutputRatio = 100
        settings.timeRange = CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 600),
                                         duration: CMTime(seconds: length, preferredTimescale: 600))
        progress("Encoding a \(Int(length.rounded()))-second sample", 0)
        let r = try await VideoReencoder.encode(original, to: out, settings: settings) { progress("Encoding a \(Int(length.rounded()))-second sample", $0) }
        let span = Double(info.fileBytes) * length / max(info.duration, 0.001)
        progress("Comparing", nil)
        let q = try await VideoQuality.compare(original, out, samples: 3, maxDimension: 960, range: (start, length))
        return Result(original: original, encoded: out, start: start, length: length,
                      ratio: Double(r.outputBytes) / max(span, 1), psnr: q.minimum, ssim: q.ssimMinimum)
    }

    /// Frees one video's preview files.
    public static func clear(id: String) { try? FileManager.default.removeItem(at: directory(id)) }

    /// Frees the preview cache.
    public static func clear() { try? FileManager.default.removeItem(at: root) }
}

/// Plays videos straight from Photos (streaming from iCloud if needed). Read-only.
public enum PhotosVideo {
    public enum LoadError: Error { case notFound, unavailable }

    /// The video's original (not an edited render), as an AVAsset. `preview` asks for a
    /// medium-quality stream of the current version instead, which starts quickly.
    public static func asset(_ id: String, preview: Bool = false) async throws -> AVAsset {
        let opts = PHFetchOptions(); opts.includeHiddenAssets = true
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: opts).firstObject else { throw LoadError.notFound }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = preview ? .mediumQualityFormat : .highQualityFormat
        options.version = preview ? .current : .original
        return try await withCheckedThrowingContinuation { c in
            PHImageManager.default().requestAVAsset(forVideo: a, options: options) { asset, _, info in
                if let asset { c.resume(returning: UncheckedAsset(asset).value) }
                else if let e = info?[PHImageErrorKey] as? Error { c.resume(throwing: e) }
                else { c.resume(throwing: LoadError.unavailable) }
            }
        }
    }

    final class UncheckedAsset: @unchecked Sendable { let value: AVAsset; init(_ v: AVAsset) { value = v } }
}

extension ReplaceJournal {
    /// The latest journal item for an original.
    public func latest(forSource id: String) throws -> Item? { try items().last { $0.sourceID == id } }
}
