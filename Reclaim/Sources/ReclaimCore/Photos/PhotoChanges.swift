import Foundation
import Photos

/// Incremental Photos rescans from PhotoKit's persistent change history (macOS 13+).
extension PhotoScanner {
    public struct ChangeSet: Sendable {
        public var upserted: [AssetRecord]
        public var deleted: [String]
        /// Album membership for every asset (album changes don't always mark the asset changed).
        public var albumCounts: [String: Int]
        /// Token to store for the next incremental scan.
        public var token: Data
        public var changeCount: Int
        public var duration: Duration
    }

    public enum ChangeError: Error, Equatable {
        /// History doesn't reach back to the token, or can't be reconstructed: do a full scan.
        case needsFullScan
    }

    /// The library's current change token, archived. Take it *before* a full scan so changes made
    /// during the scan show up again in the next incremental scan (applying them twice is harmless).
    public static func currentChangeToken() throws -> Data {
        try NSKeyedArchiver.archivedData(withRootObject: PHPhotoLibrary.shared().currentChangeToken,
                                         requiringSecureCoding: true)
    }

    /// Everything that changed since `tokenData`. Throws `ChangeError.needsFullScan` when the
    /// history is gone or unreadable.
    public static func changes(since tokenData: Data) throws -> ChangeSet {
        let clock = ContinuousClock()
        let start = clock.now
        let status = authorization
        guard status == .authorized || status == .limited else { throw ScanError.notAuthorized }
        guard let token = try NSKeyedUnarchiver.unarchivedObject(ofClass: PHPersistentChangeToken.self, from: tokenData) else {
            throw ChangeError.needsFullScan
        }
        let newToken = try currentChangeToken()

        var changed = Set<String>()
        var deleted = Set<String>()
        var changeCount = 0
        do {
            let result = try PHPhotoLibrary.shared().fetchPersistentChanges(since: token)
            for change in result {
                changeCount += 1
                let details = try change.changeDetails(for: .asset)
                changed.formUnion(details.insertedLocalIdentifiers)
                changed.formUnion(details.updatedLocalIdentifiers)
                deleted.formUnion(details.deletedLocalIdentifiers)
            }
        } catch let error as PHPhotosError
            where error.code == .persistentChangeTokenExpired || error.code == .persistentChangeDetailsUnavailable {
            throw ChangeError.needsFullScan
        }
        try Task.checkCancellation()

        let (albumCounts, _) = try userAlbumMembership()
        var upserted: [AssetRecord] = []
        if !changed.isEmpty {
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(changed), options: allAssetsOptions())
            autoreleasepool {
                assets.enumerateObjects { asset, _, _ in
                    upserted.append(record(for: asset, albumCounts: albumCounts))
                }
            }
        }
        // Changed IDs that no longer fetch (deleted later, or now excluded) count as deleted.
        let fetched = Set(upserted.map(\.localIdentifier))
        deleted.formUnion(changed.subtracting(fetched))
        deleted.subtract(fetched)
        return ChangeSet(upserted: upserted, deleted: deleted.sorted(), albumCounts: albumCounts,
                         token: newToken, changeCount: changeCount, duration: clock.now - start)
    }
}
