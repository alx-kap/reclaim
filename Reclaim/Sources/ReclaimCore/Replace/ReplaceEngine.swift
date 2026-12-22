import AVFoundation
import CoreLocation
import Foundation
import Photos

/// Replaces videos with smaller re-encodes (ARCHITECTURE.md → Replace engine):
/// plan → download → transform → verify file → create → verify asset, journaled before every
/// step; then, as a separate call after the user confirms, delete the originals (Apple's
/// system confirmation; Recently Deleted). Resumable from the journal. During development
/// every Photos change is gated by `TestSetGuard` (test copies only).
public final class ReplaceEngine: @unchecked Sendable {
    public struct Options: Sendable {
        public var minimumBytes: Int64 = 20_000_000
        /// Sanity floor for the encode, at 960 px over 4 frames (presets measured ≥ 34 dB / 0.92 at 1920 px).
        public var minimumPSNR = 30.0
        public var minimumSSIM = 0.90
        public var workRoot = ReclaimPaths.work.appending(path: "replace")
        /// Development only: end the process abruptly at this point, to test resuming from the journal.
        public var crashAt: CrashPoint?
        public init() {}
    }

    /// Where a resume test can end the process (`exit`, no cleanup), as a crash or force-quit would.
    public enum CrashPoint: String, Sendable, CaseIterable {
        case afterDownload            // journal: downloaded
        case beforeCreate             // journal: creating, no new item yet
        case afterCreate              // journal: creating, new item exists
        case beforeDelete             // journal: deleteRequested, originals still there
        case afterDelete              // journal: deleteRequested, originals deleted
    }

    func crashIfRequested(_ point: CrashPoint) {
        guard options.crashAt == point else { return }
        FileHandle.standardError.write(Data("Reclaim: simulated crash at \(point.rawValue)\n".utf8))
        exit(86)
    }

    public enum EngineError: Error, CustomStringConvertible {
        case sourceMissing
        case fileCheck(String)
        case assetCheck(String)
        case creationFailed
        public var description: String {
            switch self {
            case .sourceMissing: "the original is no longer in the library"
            case .fileCheck(let s): "file check failed: \(s)"
            case .assetCheck(let s): "check of the new item failed: \(s)"
            case .creationFailed: "Photos created no item"
            }
        }
    }

    public let journal: ReplaceJournal
    public let registry: TestSetRegistry
    public let options: Options

    public init(journal: ReplaceJournal, registry: TestSetRegistry = .init(), options: Options = .init()) {
        self.journal = journal; self.registry = registry; self.options = options
    }

    // MARK: Plan

    /// Journals a batch: one item per identifier, `planned` with a snapshot of what must be
    /// carried, or `skipped` with the reason. Returns the batch id.
    public func plan(_ ids: [String], preset: ReencodeProfile.Preset, now: Date = Date()) throws -> String {
        try plan(ids.map { ($0, preset) }, now: now)
    }

    /// Same, with a preset per video. `existing` adds to that batch instead of starting one, so
    /// videos queued during a run are removed under the same Photos confirmation.
    public func plan(_ entries: [(id: String, preset: ReencodeProfile.Preset)], into existing: String? = nil,
                     now: Date = Date()) throws -> String {
        try TestSetGuard.check(entries.map(\.id), registry: registry)
        let batch = existing ?? "\(ISO8601DateFormatter().string(from: now))-\(UUID().uuidString.prefix(4))"
        for (id, preset) in entries {
            guard let asset = Self.fetch(id) else {
                try journal.add(batch: batch, sourceID: id, preset: preset.rawValue, state: .skipped, snapshot: nil, note: "not found")
                continue
            }
            if let reason = skipReason(asset) {
                try journal.add(batch: batch, sourceID: id, preset: preset.rawValue, state: .skipped, snapshot: nil, note: reason)
            } else {
                try journal.add(batch: batch, sourceID: id, preset: preset.rawValue, snapshot: Self.snapshot(asset))
            }
        }
        return batch
    }

    func skipReason(_ a: PHAsset) -> String? {
        if a.mediaType != .video { return "not a video" }
        if a.mediaSubtypes.contains(.videoHighFrameRate) { return "slo-mo" }
        if a.mediaSubtypes.contains(.videoCinematic) { return "Cinematic" }
        if a.mediaSubtypes.contains(.spatialMedia) { return "spatial" }
        if a.hasAdjustments { return "edited" }
        if a.sourceType != .typeUserLibrary { return "not in your own library" }
        if !ReencodeProfile.Resolution(width: a.pixelWidth, height: a.pixelHeight).isSupported { return "720p or lower" }
        let videos = PHAssetResource.assetResources(for: a).filter { $0.type == .video }
        guard videos.count == 1, let bytes = ResourceSize.bytes(of: videos[0]) else { return "unexpected resources" }
        if bytes < options.minimumBytes { return "under \(options.minimumBytes / 1_000_000) MB" }
        let shared = PHAssetCollection.fetchAssetCollectionsContaining(a, with: .album, options: nil)
        var inShared = false
        shared.enumerateObjects { c, _, stop in if c.assetCollectionSubtype == .albumCloudShared { inShared = true; stop.pointee = true } }
        if inShared { return "in a shared album" }
        return nil
    }

    static func snapshot(_ a: PHAsset) -> ReplaceJournal.Snapshot {
        let video = PHAssetResource.assetResources(for: a).first { $0.type == .video }
        return .init(creationDate: a.creationDate, latitude: a.location?.coordinate.latitude,
                     longitude: a.location?.coordinate.longitude, altitude: a.location?.altitude,
                     isFavorite: a.isFavorite, albumIDs: userAlbumIDs(a), duration: a.duration,
                     pixelWidth: a.pixelWidth, pixelHeight: a.pixelHeight,
                     originalFilename: video?.originalFilename ?? "video.mov",
                     originalBytes: video.flatMap { ResourceSize.bytes(of: $0) } ?? 0)
    }

    static func userAlbumIDs(_ a: PHAsset) -> [String] {
        var ids: [String] = []
        PHAssetCollection.fetchAssetCollectionsContaining(a, with: .album, options: nil).enumerateObjects { c, _, _ in
            if c.assetCollectionSubtype == .albumRegular { ids.append(c.localIdentifier) }
        }
        return ids.sorted()
    }

    static func fetch(_ id: String) -> PHAsset? {
        let o = PHFetchOptions(); o.includeHiddenAssets = true; o.includeAllBurstAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: o).firstObject
    }

    // MARK: Run (up to assetVerified)

    /// Advances every unfinished item of `batch` up to `assetVerified` (or failed/skipped).
    /// Nothing is deleted here. Safe to call again after a crash: each item resumes from its state.
    /// What the engine is doing for one journal item; `fraction` nil marks the start of a phase.
    public struct Progress: Sendable {
        public enum Phase: String, Sendable { case downloading, encoding, checkingFile, adding, checkingItem, finished }
        public var item: Int64
        public var phase: Phase
        public var fraction: Double?
    }

    public func run(batch: String, progress: @escaping @Sendable (Progress) -> Void = { _ in }) async {
        guard let items = try? journal.items(batch: batch) else { return }
        for item in items {
            if Task.isCancelled { return }
            await run(item, progress: progress)
        }
    }

    /// Same, for one item. Cancelling the task stops it at the next safe point: before the new
    /// copy is created, or after it has been created and checked. The journal keeps the state,
    /// so it can be resumed (`run`) or dropped (`cancel`).
    public func run(itemID: Int64, progress: @escaping @Sendable (Progress) -> Void = { _ in }) async {
        guard let item = try? journal.items().first(where: { $0.id == itemID }) else { return }
        await run(item, progress: progress)
    }

    private func run(_ item: ReplaceJournal.Item, progress: @escaping @Sendable (Progress) -> Void) async {
        guard !item.state.isFinal && item.state != .assetVerified else { return }
        do {
            try await advance(item, progress: progress)
        } catch {
            // Media frameworks report an interruption with errors of their own; that isn't a failure.
            if error is CancellationError || Task.isCancelled { return }
            try? journal.update(item.id, to: .failed, note: "\(error)")
            cleanUp(item)
        }
        progress(.init(item: item.id, phase: .finished))
    }

    // MARK: Cancel

    /// Drops an item for good: deletes its temp files and leaves the original as it is. Call it
    /// only when the item isn't running. If Photos already has the new copy, that copy is
    /// checked and kept (`assetVerified`; `undo` removes it). Returns the state it ended in.
    @discardableResult
    public func cancel(itemID: Int64) throws -> ReplaceJournal.State {
        guard let item = try journal.items().first(where: { $0.id == itemID }) else { return .cancelled }
        var newID = item.newID
        if item.state == .creating, let snap = item.snapshot, let found = findCreated(like: snap, excluding: item.sourceID) {
            try registry.add([.init(localIdentifier: found, sourceIdentifier: item.sourceID, note: "replacement of \(item.sourceID) (recovered)")])
            try journal.update(item.id, to: .created, newID: found, note: "recovered after interruption")
            newID = found
        } else if item.state.isBeforeCreate || item.state == .creating {
            try journal.update(item.id, to: .cancelled)
            cleanUp(item)
            return .cancelled
        } else if item.state != .created {
            return item.state
        }
        cleanUp(item)
        do {
            guard let newID, let snap = item.snapshot else { throw EngineError.creationFailed }
            let summary = try verifyAsset(newID, like: snap, outputBytes: item.outputBytes)
            try journal.update(item.id, to: .assetVerified, note: summary)
            return .assetVerified
        } catch {
            try journal.update(item.id, to: .failed, note: "\(error)")
            return .failed
        }
    }

    func advance(_ start: ReplaceJournal.Item, progress: @escaping @Sendable (Progress) -> Void) async throws {
        let id = start.id
        func report(_ phase: Progress.Phase, _ fraction: Double? = nil) { progress(.init(item: id, phase: phase, fraction: fraction)) }
        guard let snap = start.snapshot, let preset = ReencodeProfile.Preset(rawValue: start.preset) else {
            throw EngineError.fileCheck("journal item has no snapshot")
        }
        let dir = workDir(start), src = dir.appending(path: snap.originalFilename), out = dir.appending(path: "out.mov")
        var state = start.state
        var outputBytes = start.outputBytes
        var newID = start.newID
        let fm = FileManager.default

        while true {
            // The last safe point to stop is right before the new copy is created.
            if state.isBeforeCreate { try Task.checkCancellation() }
            switch state {
            case .planned:
                try TestSetGuard.check([start.sourceID], registry: registry)
                if let cached = ReencodePreview.cachedOriginal(id: start.sourceID, filename: snap.originalFilename,
                                                               bytes: snap.originalBytes) {
                    // Already downloaded for a preview: an APFS clone costs no time or space.
                    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    try? FileManager.default.removeItem(at: src)
                    try FileManager.default.copyItem(at: cached, to: src)
                    try journal.update(start.id, to: .downloaded, note: "reused the preview download"); state = .downloaded
                    crashIfRequested(.afterDownload)
                    continue
                }
                report(.downloading)
                _ = try await OriginalDownloader.downloadVideo(localIdentifier: start.sourceID, to: dir) { p in
                    progress(.init(item: id, phase: .downloading, fraction: p))
                }
                try journal.update(start.id, to: .downloaded); state = .downloaded
                crashIfRequested(.afterDownload)

            case .downloaded:
                guard fm.fileExists(atPath: src.path) else { state = .planned; continue }
                report(.encoding)
                let result: VideoReencoder.Result
                do {
                    result = try await VideoReencoder.encode(src, to: out, settings: .init(preset: preset)) { p in
                        progress(.init(item: id, phase: .encoding, fraction: p))
                    }
                } catch VideoReencoder.EncodeError.notSmaller(let ratio) {
                    try journal.update(start.id, to: .skipped, note: "would only shrink to \(Int(ratio * 100))%")
                    cleanUp(start); return
                } catch VideoReencoder.EncodeError.notSupported(let what) {
                    try journal.update(start.id, to: .skipped, note: "not supported: \(what)")
                    cleanUp(start); return
                }
                if !result.droppedTracks.isEmpty { throw EngineError.fileCheck("would drop tracks \(result.droppedTracks)") }
                if result.droppedDolbyVision { throw EngineError.fileCheck("would drop Dolby Vision") }
                outputBytes = result.outputBytes
                try journal.update(start.id, to: .transformed, outputBytes: result.outputBytes,
                                   note: String(format: "ratio %.2f", result.ratio))
                state = .transformed

            case .transformed:
                guard fm.fileExists(atPath: out.path), fm.fileExists(atPath: src.path) else { state = .planned; continue }
                report(.checkingFile)
                let summary = try await verifyFile(src, out)
                try journal.update(start.id, to: .fileVerified, note: summary); state = .fileVerified

            case .fileVerified:
                guard fm.fileExists(atPath: out.path) else { state = .planned; continue }
                try TestSetGuard.check([start.sourceID], registry: registry)
                guard let source = Self.fetch(start.sourceID) else { throw EngineError.sourceMissing }
                report(.adding)
                try journal.update(start.id, to: .creating)
                crashIfRequested(.beforeCreate)
                let created = try await create(out, like: snap, location: source.location)
                crashIfRequested(.afterCreate)
                try registry.add([.init(localIdentifier: created, sourceIdentifier: start.sourceID, note: "replacement of \(start.sourceID)")])
                try journal.update(start.id, to: .created, newID: created)
                newID = created; state = .created
                cleanUp(start)

            case .creating:
                if let found = findCreated(like: snap, excluding: start.sourceID) {
                    try registry.add([.init(localIdentifier: found, sourceIdentifier: start.sourceID, note: "replacement of \(start.sourceID) (recovered)")])
                    try journal.update(start.id, to: .created, newID: found, note: "recovered after interruption")
                    newID = found; state = .created
                    cleanUp(start)
                } else {
                    try journal.update(start.id, to: .fileVerified, note: "creation was interrupted; retrying")
                    state = .fileVerified
                }

            case .created:
                guard let newID else { throw EngineError.creationFailed }
                report(.checkingItem)
                let summary = try verifyAsset(newID, like: snap, outputBytes: outputBytes)
                try journal.update(start.id, to: .assetVerified, note: summary)
                return

            case .deleteRequested:
                try resolveDelete(start); return

            case .reverting:
                try resolveUndo(start); return

            case .assetVerified, .done, .failed, .skipped, .reverted, .cancelled:
                return
            }
        }
    }

    func workDir(_ item: ReplaceJournal.Item) -> URL {
        options.workRoot.appending(path: item.batch.replacingOccurrences(of: ":", with: "-")).appending(path: "\(item.id)")
    }

    func cleanUp(_ item: ReplaceJournal.Item) {
        let dir = workDir(item)
        try? FileManager.default.removeItem(at: dir)
        WorkCleaner.removeIfEmpty(dir.deletingLastPathComponent())
        ReencodePreview.clear(id: item.sourceID)
    }

    // MARK: Checks

    /// fileVerified: plays, decodes first/last frames, same duration/size/date/location, sane quality.
    func verifyFile(_ src: URL, _ out: URL) async throws -> String {
        let outAsset = AVURLAsset(url: out)
        guard try await outAsset.load(.isPlayable) else { throw EngineError.fileCheck("not playable") }
        let a = try await VideoInfo.probe(src), b = try await VideoInfo.probe(out)
        guard b.codec == "hvc1" else { throw EngineError.fileCheck("codec \(b.codec)") }
        guard abs(a.duration - b.duration) <= 0.1 else { throw EngineError.fileCheck(String(format: "duration %.2f vs %.2f s", b.duration, a.duration)) }
        guard a.width == b.width, a.height == b.height else { throw EngineError.fileCheck("size \(b.width)×\(b.height) vs \(a.width)×\(a.height)") }
        guard a.isHDR == b.isHDR else { throw EngineError.fileCheck("HDR changed") }
        for key in [AVMetadataKey.quickTimeMetadataKeyCreationDate, .quickTimeMetadataKeyLocationISO6709] {
            let x = try await Self.metadataString(src, key), y = try await Self.metadataString(out, key)
            if x != y { throw EngineError.fileCheck("\(key.rawValue) differs") }
        }
        let g = VideoQuality.generator(out, 480)
        _ = try await g.image(at: .zero)
        _ = try await g.image(at: CMTime(seconds: max(0, b.duration - 0.1), preferredTimescale: 600))
        let q = try await VideoQuality.compare(src, out, samples: 4, maxDimension: 960)
        guard q.minimum >= options.minimumPSNR, q.ssimMinimum >= options.minimumSSIM else {
            throw EngineError.fileCheck(String(format: "quality too low (PSNR %.1f, SSIM %.3f)", q.minimum, q.ssimMinimum))
        }
        return String(format: "ratio %.2f, PSNR min %.1f dB, SSIM min %.3f", Double(b.fileBytes) / Double(max(a.fileBytes, 1)), q.minimum, q.ssimMinimum)
    }

    static func metadataString(_ url: URL, _ key: AVMetadataKey) async throws -> String? {
        let items = try await AVURLAsset(url: url).load(.metadata)
        guard let id = AVMetadataItem.identifier(forKey: key, keySpace: .quickTimeMetadata) else { return nil }
        for item in AVMetadataItem.metadataItems(from: items, filteredByIdentifier: id) {
            if let s = try await item.load(.stringValue) { return s }
        }
        return nil
    }

    /// assetVerified: the new item matches the snapshot.
    func verifyAsset(_ id: String, like s: ReplaceJournal.Snapshot, outputBytes: Int64?) throws -> String {
        guard let a = Self.fetch(id) else { throw EngineError.assetCheck("new item not found") }
        var problems: [String] = []
        if a.mediaType != .video { problems.append("not a video") }
        switch (a.creationDate, s.creationDate) {
        case let (x?, y?) where abs(x.timeIntervalSince(y)) < 0.001: break
        case (nil, nil): break
        default: problems.append("date \(String(describing: a.creationDate)) vs \(String(describing: s.creationDate))")
        }
        var distance: Double?
        switch (a.location, s.latitude, s.longitude) {
        case (nil, nil, _), (nil, _, nil): break
        case let (l?, lat?, lon?):
            distance = l.distance(from: CLLocation(latitude: lat, longitude: lon))
            if distance! > 1 { problems.append(String(format: "location %.1f m off", distance!)) }
        default: problems.append("location missing or unexpected")
        }
        if a.isFavorite != s.isFavorite { problems.append("favorite \(a.isFavorite)") }
        let albums = Self.userAlbumIDs(a)
        if albums != s.albumIDs { problems.append("albums \(albums.count) vs \(s.albumIDs.count)") }
        if abs(a.duration - s.duration) > 0.1 { problems.append(String(format: "duration %.2f vs %.2f", a.duration, s.duration)) }
        if a.pixelWidth != s.pixelWidth || a.pixelHeight != s.pixelHeight { problems.append("size \(a.pixelWidth)×\(a.pixelHeight)") }
        let video = PHAssetResource.assetResources(for: a).filter { $0.type == .video }
        let bytes = video.first.flatMap { ResourceSize.bytes(of: $0) }
        if video.count != 1 { problems.append("\(video.count) video resources") }
        if let outputBytes, let bytes, bytes != outputBytes { problems.append("stored \(bytes) bytes, encoded \(outputBytes)") }
        if !problems.isEmpty { throw EngineError.assetCheck(problems.joined(separator: "; ")) }
        return "date, location\(distance.map { String(format: " (%.1f m)", $0) } ?? " (none)"), favorite, \(albums.count) album(s), duration, size, \(bytes.map { "\($0 / 1_000_000) MB" } ?? "size unknown") OK"
    }

    // MARK: Photos changes

    func create(_ file: URL, like s: ReplaceJournal.Snapshot, location: CLLocation?) async throws -> String {
        let albums = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: s.albumIDs, options: nil)
        let box = TestSetImporter.IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            let opts = PHAssetResourceCreationOptions()
            opts.originalFilename = s.originalFilename
            req.addResource(with: .video, fileURL: file, options: opts)
            req.creationDate = s.creationDate
            req.location = location
            req.isFavorite = s.isFavorite
            guard let placeholder = req.placeholderForCreatedAsset else { return }
            box.id = placeholder.localIdentifier
            albums.enumerateObjects { c, _, _ in
                PHAssetCollectionChangeRequest(for: c)?.addAssets([placeholder] as NSArray)
            }
        }
        guard let id = box.id else { throw EngineError.creationFailed }
        return id
    }

    /// After an interrupted creation: a video with the same date and filename that isn't the
    /// original and isn't already some item's replacement.
    func findCreated(like s: ReplaceJournal.Snapshot, excluding source: String) -> String? {
        guard let date = s.creationDate else { return nil }
        let known = Set(((try? journal.items()) ?? []).compactMap(\.newID))
        let o = PHFetchOptions()
        o.includeHiddenAssets = true
        o.predicate = NSPredicate(format: "creationDate == %@ AND mediaType == %d", date as NSDate, PHAssetMediaType.video.rawValue)
        var found: String?
        PHAsset.fetchAssets(with: o).enumerateObjects { a, _, stop in
            guard a.localIdentifier != source, !known.contains(a.localIdentifier) else { return }
            if PHAssetResource.assetResources(for: a).contains(where: { $0.type == .video && $0.originalFilename == s.originalFilename }) {
                found = a.localIdentifier; stop.pointee = true
            }
        }
        return found
    }

    // MARK: Delete originals

    /// Deletes the originals of every `assetVerified` item in `batch`, in one system-confirmed
    /// change (Recently Deleted). Journaled first; if the user cancels, items go back to
    /// `assetVerified`. Returns how many originals were deleted.
    @discardableResult
    public func deleteOriginals(batch: String) async throws -> Int {
        let items = try journal.items(batch: batch)
        for item in items where item.state == .deleteRequested { try resolveDelete(item) }
        let ready = try journal.items(batch: batch).filter { $0.state == .assetVerified && $0.newID != nil }
        guard !ready.isEmpty else { return 0 }
        let ids = ready.map(\.sourceID)
        try TestSetGuard.check(ids, registry: registry)
        // Re-check that each replacement still exists before touching its original.
        for item in ready where Self.fetch(item.newID!) == nil {
            try journal.update(item.id, to: .failed, note: "replacement disappeared before deletion; original kept")
        }
        let confirmed = try journal.items(batch: batch).filter { $0.state == .assetVerified && $0.newID != nil }
        guard !confirmed.isEmpty else { return 0 }
        for item in confirmed { try journal.update(item.id, to: .deleteRequested) }
        crashIfRequested(.beforeDelete)
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: confirmed.map(\.sourceID), options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch {
            for item in confirmed { try journal.update(item.id, to: .assetVerified, note: "deletion not done: \(error.localizedDescription)") }
            throw error
        }
        crashIfRequested(.afterDelete)
        for item in confirmed { try resolveDelete(item) }
        return try journal.items(batch: batch).filter { item in confirmed.contains { $0.id == item.id } && item.state == .done }.count
    }

    // MARK: Undo

    /// Undo for an item whose replacement exists but whose original hasn't been removed:
    /// deletes the *new* item (system confirmation; Recently Deleted) and keeps the original.
    /// Journaled first; if the user cancels, the item stays `assetVerified`.
    public func undo(itemID: Int64) async throws {
        guard let item = try journal.items().first(where: { $0.id == itemID }) else { return }
        if item.state == .reverting { try resolveUndo(item); return }
        guard item.state == .assetVerified, let newID = item.newID else { return }
        try TestSetGuard.check([newID], registry: registry)
        guard Self.fetch(item.sourceID) != nil else {
            throw EngineError.assetCheck("the original is gone; undo would leave no copy")
        }
        try journal.update(item.id, to: .reverting)
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: [newID], options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch {
            try journal.update(item.id, to: .assetVerified, note: "undo not done: \(error.localizedDescription)")
            throw error
        }
        try resolveUndo(item)
    }

    func resolveUndo(_ item: ReplaceJournal.Item) throws {
        if let newID = item.newID, Self.fetch(newID) != nil {
            try journal.update(item.id, to: .assetVerified, note: "new copy still present; undo can be retried")
        } else {
            try journal.update(item.id, to: .reverted, note: "new copy moved to Recently Deleted; original kept")
        }
    }

    func resolveDelete(_ item: ReplaceJournal.Item) throws {
        if Self.fetch(item.sourceID) == nil {
            try journal.update(item.id, to: .done, note: "original moved to Recently Deleted")
        } else {
            try journal.update(item.id, to: .assetVerified, note: "original still present; deletion can be retried")
        }
    }
}
