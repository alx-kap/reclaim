import AppKit
import Photos

/// Photos permission and thumbnails, so the app layer doesn't need PhotoKit types.
public enum PhotoLibraryAccess {
    public enum Status: Sendable { case notDetermined, denied, limited, authorized }

    public static var status: Status { map(PHPhotoLibrary.authorizationStatus(for: .readWrite)) }

    /// PhotoKit may be used. Any library call made before access is decided makes macOS ask on
    /// its own, so read paths check this and Reclaim asks only from its own Allow button.
    public static var isGranted: Bool { status == .authorized || status == .limited }

    public static func request() async -> Status {
        map(await PHPhotoLibrary.requestAuthorization(for: .readWrite))
    }

    static func map(_ s: PHAuthorizationStatus) -> Status {
        switch s {
        case .authorized: .authorized
        case .limited: .limited
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    /// Opens System Settings → Privacy & Security → Photos.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!

    /// A thumbnail for an asset, about `pixels` on its long edge. May download a small
    /// derivative from iCloud; never the original. Read-only.
    public static func thumbnail(localIdentifier: String, pixels: CGFloat) async -> CGImage? {
        if DemoLibrary.isActive { return DemoLibrary.thumbnail(localIdentifier, pixels: pixels) }
        // Without access, fetching would make macOS ask on its own; Reclaim asks only from its Allow button.
        guard isGranted else { return nil }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            return nil
        }
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = true
        options.isSynchronous = false
        return await withCheckedContinuation { continuation in
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: pixels, height: pixels),
                                                  contentMode: .aspectFit, options: options) { image, _ in
                continuation.resume(returning: image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            }
        }
    }
}
