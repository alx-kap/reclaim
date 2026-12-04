import Foundation
import Photos

/// Reads the whole System Photo Library into `AssetRecord`s. Read-only.
///
/// Measured on the author's library (ARCHITECTURE.md → S1): ~800 assets/s, so ~26 s for 21k
/// assets. Records are delivered in batches so the index can store them as they arrive.
public struct PhotoScanner: Sendable {
    public enum Event: Sendable {
        /// Album membership map built; `total` assets will follow.
        case started(total: Int)
        case batch([AssetRecord])
        case progress(done: Int, total: Int)
        case finished(Summary)
    }

    public struct Summary: Sendable {
        public var assetCount: Int
        public var userAlbumCount: Int
        public var albumMapTime: Duration
        public var enumerationTime: Duration
    }

    public var batchSize = 500

    public init() {}

    public static var authorization: PHAuthorizationStatus {
        PHPhotoLibrary.authorizationStatus(for: .readWrite)
    }

    public static func requestAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    /// Every asset: bursts, hidden items and Shared Album items included.
    static func allAssetsOptions() -> PHFetchOptions {
        let o = PHFetchOptions()
        o.includeAllBurstAssets = true
        o.includeHiddenAssets = true
        o.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        return o
    }

    /// Scans the library. Cancel by cancelling the consuming task (or dropping the stream).
    public func scan() -> AsyncThrowingStream<Event, Error> {
        let batchSize = self.batchSize
        return AsyncThrowingStream { continuation in
            let task = Task.detached(priority: .utility) {
                do {
                    try Self.run(batchSize: batchSize) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    static func run(batchSize: Int, emit: (Event) -> Void) throws {
        let status = authorization
        guard status == .authorized || status == .limited else { throw ScanError.notAuthorized }

        let clock = ContinuousClock()
        let t0 = clock.now
        let (albumCounts, albumTotal) = try userAlbumMembership()
        let albumMapTime = clock.now - t0

        let assets = PHAsset.fetchAssets(with: allAssetsOptions())
        let total = assets.count
        emit(.started(total: total))

        let t1 = clock.now
        var start = 0
        while start < total {
            try Task.checkCancellation()
            let end = min(start + batchSize, total)
            let batch: [AssetRecord] = autoreleasepool {
                (start..<end).map { record(for: assets.object(at: $0), albumCounts: albumCounts) }
            }
            emit(.batch(batch))
            emit(.progress(done: end, total: total))
            start = end
        }
        emit(.finished(Summary(assetCount: total, userAlbumCount: albumTotal,
                               albumMapTime: albumMapTime, enumerationTime: clock.now - t1)))
    }

    /// Walks every regular user album once (cheaper than asking per asset) and counts how many
    /// albums each asset is in. Albums inside folders are included; smart and shared albums aren't.
    static func userAlbumMembership() throws -> ([String: Int], Int) {
        let albums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil)
        var counts: [String: Int] = [:]
        let opts = allAssetsOptions()
        for i in 0..<albums.count {
            try Task.checkCancellation()
            autoreleasepool {
                let assets = PHAsset.fetchAssets(in: albums.object(at: i), options: opts)
                assets.enumerateObjects { asset, _, _ in counts[asset.localIdentifier, default: 0] += 1 }
            }
        }
        return (counts, albums.count)
    }

    static func record(for asset: PHAsset, albumCounts: [String: Int]) -> AssetRecord {
        let resources = PHAssetResource.assetResources(for: asset).map { r in
            ResourceRecord(kind: .init(rawValue: r.type.rawValue), uti: r.uniformTypeIdentifier,
                           filename: r.originalFilename, bytes: ResourceSize.bytes(of: r),
                           isLocal: ResourceSize.isLocal(r))
        }
        return AssetRecord(
            localIdentifier: asset.localIdentifier,
            mediaKind: AssetRecord.MediaKind(rawValue: asset.mediaType.rawValue) ?? .unknown,
            subtypes: AssetSubtypes(rawValue: asset.mediaSubtypes.rawValue),
            source: source(asset.sourceType),
            burstIdentifier: asset.burstIdentifier,
            burstSelection: BurstSelection(rawValue: asset.burstSelectionTypes.rawValue),
            representsBurst: asset.representsBurst,
            isFavorite: asset.isFavorite,
            isHidden: asset.isHidden,
            hasAdjustments: asset.hasAdjustments,
            creationDate: asset.creationDate,
            pixelWidth: asset.pixelWidth,
            pixelHeight: asset.pixelHeight,
            duration: asset.duration,
            userAlbumCount: albumCounts[asset.localIdentifier] ?? 0,
            resources: resources
        )
    }

    static func source(_ s: PHAssetSourceType) -> AssetRecord.Source {
        if s.contains(.typeUserLibrary) { return .userLibrary }
        if s.contains(.typeCloudShared) { return .sharedAlbum }
        if s.contains(.typeiTunesSynced) { return .iTunesSynced }
        return .other
    }

    public enum ScanError: Error { case notAuthorized }
}
