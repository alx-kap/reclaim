import Foundation
import Photos

/// Copies an asset's original resource out of Photos (downloading it from iCloud if needed)
/// into our work folder. Read-only: Photos is not changed. Cancellable.
public enum OriginalDownloader {
    public enum DownloadError: Error, Equatable {
        case assetNotFound, resourceNotFound
        case sizeMismatch(expected: Int64, got: Int64)
    }

    /// Downloads the `.video` resource of a video asset to `directory/<original filename>`.
    /// `progress` gets 0…1 from iCloud. Throws CancellationError when the task is cancelled.
    public static func downloadVideo(localIdentifier: String, to directory: URL,
                                     progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws -> URL {
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [localIdentifier], options: nil).firstObject else {
            throw DownloadError.assetNotFound
        }
        guard let resource = PHAssetResource.assetResources(for: asset).first(where: { $0.type == .video }) else {
            throw DownloadError.resourceNotFound
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: resource.originalFilename)
        try? FileManager.default.removeItem(at: url)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)

        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        options.progressHandler = { progress($0) }
        let manager = PHAssetResourceManager.default()
        let box = RequestBox()

        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    var writeError: Error?
                    box.id = manager.requestData(for: resource, options: options, dataReceivedHandler: { data in
                        guard writeError == nil else { return }
                        do { try handle.write(contentsOf: data) } catch { writeError = error }
                    }, completionHandler: { error in
                        if let e = error ?? writeError { c.resume(throwing: e) } else { c.resume() }
                    })
                }
            } onCancel: {
                if let id = box.id { manager.cancelDataRequest(id) }
            }
            try handle.close()
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: url)
            if Task.isCancelled { throw CancellationError() }
            throw error
        }

        let expected = ResourceSize.bytes(of: resource) ?? 0
        let got = (try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
        if expected > 0 && expected != got {
            try? FileManager.default.removeItem(at: url)
            throw DownloadError.sizeMismatch(expected: expected, got: got)
        }
        return url
    }

    private final class RequestBox: @unchecked Sendable { var id: PHAssetResourceDataRequestID? }
}
