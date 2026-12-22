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
    /// `progress` gets 0…1: the larger of iCloud's own figure and the bytes received so far,
    /// reported in steps of at least 1%. Throws CancellationError when the task is cancelled.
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

        let tracker = DownloadProgress(total: ResourceSize.bytes(of: resource) ?? 0, report: progress)
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        options.progressHandler = { tracker.cloud($0) }
        let manager = PHAssetResourceManager.default()
        let box = RequestBox()

        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                    var writeError: Error?
                    let id = manager.requestData(for: resource, options: options, dataReceivedHandler: { data in
                        guard writeError == nil else { return }
                        do { try handle.write(contentsOf: data); tracker.received(Int64(data.count)) } catch { writeError = error }
                    }, completionHandler: { error in
                        if let e = error ?? writeError { c.resume(throwing: e) } else { c.resume() }
                    })
                    if box.started(id) { manager.cancelDataRequest(id) }
                }
            } onCancel: {
                if let id = box.cancel() { manager.cancelDataRequest(id) }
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

    /// Hands the request to whoever cancels it, also when the cancel came before the request started.
    private final class RequestBox: @unchecked Sendable {
        private let lock = NSLock()
        private var id: PHAssetResourceDataRequestID?
        private var isCancelled = false

        /// Returns true when it was already cancelled and must be stopped now.
        func started(_ id: PHAssetResourceDataRequestID) -> Bool { lock.withLock { self.id = id; return isCancelled } }
        func cancel() -> PHAssetResourceDataRequestID? { lock.withLock { isCancelled = true; return id } }
    }
}

/// Merges iCloud's progress with the bytes written so far, never going backwards, and reports
/// only when it moved by `step` (PhotoKit can call back thousands of times per video).
final class DownloadProgress: @unchecked Sendable {
    private let lock = NSLock()
    private let total: Int64
    private let step: Double
    private let report: @Sendable (Double) -> Void
    private var bytes: Int64 = 0
    private var cloudFraction = 0.0
    private var reported = -1.0

    init(total: Int64, step: Double = 0.01, report: @escaping @Sendable (Double) -> Void) {
        self.total = total; self.step = step; self.report = report
    }

    func cloud(_ fraction: Double) { update { cloudFraction = max(cloudFraction, fraction) } }

    func received(_ count: Int64) { update { bytes += count } }

    private func update(_ change: () -> Void) {
        lock.lock()
        change()
        let byBytes = total > 0 ? Double(bytes) / Double(total) : 0
        let value = min(1, max(cloudFraction, byBytes))
        let send = value - reported >= step || (value >= 1 && reported < 1)
        if send { reported = value }
        lock.unlock()
        if send { report(value) }
    }
}
