import AVFoundation
import Foundation
import Photos

/// Creates and removes the development test set (DEVELOPMENT.md → Testing destructive features).
/// Import: the first ~12 s of each cached comparison original (passthrough, so Dolby Vision,
/// timed metadata and file metadata stay) is added to the library as a *new* item in
/// "Reclaim Test", with the source's date and location, varied to cover the carry-over matrix.
/// The source items are only read. Every created item is registered for `TestSetGuard`.
public enum TestSetImporter {
    /// Adds `limit` (default all) new copies; can be run again to add more (unique filenames).
    public static func importSet(into r: SpikeReport, clipSeconds: Double = 12, limit: Int? = nil,
                                 registry: TestSetRegistry = .init(), status: @escaping @Sendable (String) -> Void) async {
        r.section("Import test set into \"\(TestSetGuard.albumTitle)\"")
        let tag = String(UUID().uuidString.prefix(4))

        let originals = ReclaimPaths.work.appending(path: "compare-originals")
        let work = ReclaimPaths.work.appending(path: "testset")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let dirs = Array(((try? FileManager.default.contentsOfDirectory(at: originals, includingPropertiesForKeys: nil)) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }.prefix(limit ?? .max))
        guard !dirs.isEmpty else { r.add("No cached originals; run --compare-encoders first."); return }

        do {
            let main = try await album(TestSetGuard.albumTitle), second = try await album(TestSetGuard.secondAlbumTitle)
            for (n, dir) in dirs.enumerated() {
                if Task.isCancelled { return }
                guard let src = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).first else { continue }
                let sourceID = dir.lastPathComponent.replacingOccurrences(of: "_", with: "/")
                guard let source = PHAsset.fetchAssets(withLocalIdentifiers: [sourceID], options: nil).firstObject else {
                    r.add("\(n + 1): source item not found, skipped"); continue
                }
                status("Test copy \(n + 1)/\(dirs.count)")
                let clip = work.appending(path: "ReclaimTest-\(tag)-\(n + 1).mov")
                try await trim(src, to: clip, seconds: clipSeconds)
                let a = try await CarryOverCheck.describe(src), b = try await CarryOverCheck.describe(clip)

                let variant = Variant(index: n)
                let box = IDBox()
                try await PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    let opts = PHAssetResourceCreationOptions()
                    opts.originalFilename = clip.lastPathComponent
                    req.addResource(with: .video, fileURL: clip, options: opts)
                    req.creationDate = source.creationDate
                    req.location = source.location
                    req.isFavorite = variant.favorite
                    req.isHidden = variant.hidden
                    guard let placeholder = req.placeholderForCreatedAsset else { return }
                    box.id = placeholder.localIdentifier
                    PHAssetCollectionChangeRequest(for: main)?.addAssets([placeholder] as NSArray)
                    if variant.secondAlbum { PHAssetCollectionChangeRequest(for: second)?.addAssets([placeholder] as NSArray) }
                }
                guard let id = box.id else { r.add("\(n + 1): created, but no identifier returned"); continue }
                try registry.add([.init(localIdentifier: id, sourceIdentifier: sourceID, note: variant.note)])
                let sameTracks = a.tracks.map { $0.components(separatedBy: " ×").first! } == b.tracks.map { $0.components(separatedBy: " ×").first! }
                r.add("\(n + 1): \(variant.note); \(b.dv ? "Dolby Vision, " : "")tracks \(sameTracks ? "same as source" : "DIFFER: \(b.tracks)"), container keys \(b.keys == a.keys ? "same" : "DIFFER"), \(((try? FileManager.default.attributesOfItem(atPath: clip.path)[.size] as? NSNumber)?.int64Value ?? 0) / 1_000_000) MB")
            }
        } catch {
            r.add("Failed: \(error)")
        }
        r.add("Registered: \((try? registry.load().count) ?? 0) item(s) in \(registry.url.path)")
    }

    /// Re-fetches every registered item and compares it with its source (read-only).
    public static func checkSet(into r: SpikeReport, registry: TestSetRegistry = .init()) {
        r.section("Check test set")
        guard let entries = try? registry.load(), !entries.isEmpty else { r.add("No registered items."); return }
        let albumIDs: (String) -> Set<String> = { title in
            var ids = Set<String>()
            for c in TestSetGuard.userAlbums(titled: title) {
                PHAsset.fetchAssets(in: c, options: nil).enumerateObjects { a, _, _ in ids.insert(a.localIdentifier) }
            }
            return ids
        }
        let main = albumIDs(TestSetGuard.albumTitle), second = albumIDs(TestSetGuard.secondAlbumTitle)
        let opts = PHFetchOptions(); opts.includeHiddenAssets = true
        for (n, e) in entries.enumerated() {
            guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [e.localIdentifier], options: opts).firstObject else {
                var inAlbum = false, inScan = false
                for c in TestSetGuard.userAlbums(titled: TestSetGuard.albumTitle) {
                    PHAsset.fetchAssets(in: c, options: opts).enumerateObjects { x, _, _ in if x.localIdentifier == e.localIdentifier { inAlbum = true } }
                }
                let all = PHFetchOptions(); all.includeHiddenAssets = true
                PHAsset.fetchAssets(with: .video, options: all).enumerateObjects { x, _, stop in
                    if x.localIdentifier == e.localIdentifier { inScan = true; stop.pointee = true }
                }
                let realSource = e.sourceIdentifier.map { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: opts).firstObject != nil }
                r.add("\(n + 1) [\(e.note)]: not returned by id; in album fetch with hidden: \(inAlbum); in full video scan with hidden: \(inScan); source \(realSource.map { $0 ? "ok" : "MISSING" } ?? "-")"); continue
            }
            // A replacement's source is a (now deleted) test copy: compare with the real video it came from.
            let root = entries.first { $0.localIdentifier == e.sourceIdentifier }?.sourceIdentifier ?? e.sourceIdentifier
            let src = root.flatMap { PHAsset.fetchAssets(withLocalIdentifiers: [$0], options: opts).firstObject }
            let sameDate = a.creationDate == src?.creationDate
            let dist = (a.location != nil && src?.location != nil) ? a.location!.distance(from: src!.location!) : -1
            let res = PHAssetResource.assetResources(for: a).map { "\($0.type.rawValue):\($0.originalFilename)" }
            // Duplicates check: other videos with the same date and filename (orphans of an interrupted run).
            let twinOpts = PHFetchOptions(); twinOpts.includeHiddenAssets = true
            var twins = 0
            if let d = a.creationDate {
                twinOpts.predicate = NSPredicate(format: "creationDate == %@", d as NSDate)
                let names = Set(PHAssetResource.assetResources(for: a).map(\.originalFilename))
                PHAsset.fetchAssets(with: .video, options: twinOpts).enumerateObjects { x, _, _ in
                    if x.localIdentifier != a.localIdentifier,
                       PHAssetResource.assetResources(for: x).contains(where: { names.contains($0.originalFilename) }) { twins += 1 }
                }
            }
            r.add("\(n + 1) [\(e.note)]: twins \(twins) fav \(a.isFavorite) hidden \(a.isHidden) albums \(main.contains(a.localIdentifier) ? "T" : "-")\(second.contains(a.localIdentifier) ? "B" : "-") date \(sameDate ? "= source" : "DIFFERS") location \(dist < 0 ? "none" : String(format: "%.1f m", dist)) \(a.pixelWidth)×\(a.pixelHeight) \(String(format: "%.1f s", a.duration)) source \(src == nil ? "MISSING" : "ok (fav \(src!.isFavorite) hidden \(src!.isHidden))") resources \(res)")
        }
    }

    /// Registry entries that are test material: copies Reclaim imported, and Reclaim's
    /// replacements *of those copies*. A replacement of anything else (the author's real trial
    /// videos in "Reclaim Trial") is the person's real video now and is never test material,
    /// even though it is registered so the guard lets Reclaim undo it.
    public static func testMaterial(_ entries: [TestSetRegistry.Entry]) -> [TestSetRegistry.Entry] {
        let copies = entries.filter { !$0.note.hasPrefix("replacement") }
        var material = Set(copies.map(\.localIdentifier))
        // Replacements can chain (a replacement of a replacement): repeat until nothing is added.
        var changed = true
        while changed {
            changed = false
            for e in entries where e.note.hasPrefix("replacement") && !material.contains(e.localIdentifier) {
                if let source = replacedID(e), material.contains(source) { material.insert(e.localIdentifier); changed = true }
            }
        }
        return entries.filter { material.contains($0.localIdentifier) }
    }

    /// The item a "replacement of <id>" entry replaced.
    static func replacedID(_ e: TestSetRegistry.Entry) -> String? {
        if let s = e.sourceIdentifier, !s.isEmpty { return s }
        guard e.note.hasPrefix("replacement of ") else { return nil }
        return e.note.dropFirst("replacement of ".count).split(separator: " ").first.map(String.init)
    }

    /// Deletes the registered test material (`testMaterial`: imported copies and replacements of
    /// them; never replacements of the author's real videos), with the system confirmation, to
    /// Recently Deleted; then the test albums if they are empty; then forgets what was deleted.
    public static func removeSet(into r: SpikeReport, registry: TestSetRegistry = .init()) async {
        r.section("Remove test set")
        do {
            let all = try registry.load()
            let material = testMaterial(all)
            r.add("Registry: \(all.count) entries; test material \(material.count); kept (replacements of real videos) \(all.count - material.count)")
            let ids = material.map(\.localIdentifier)
            let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
            var present: [String] = []
            assets.enumerateObjects { a, _, _ in present.append(a.localIdentifier) }
            if !present.isEmpty {
                try TestSetGuard.check(present, registry: registry)
                try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
            }
            r.add("Deleted \(present.count) item(s) (now in Recently Deleted); \(ids.count - present.count) were already gone.")
            try registry.remove(Set(ids))
            for title in [TestSetGuard.albumTitle, TestSetGuard.secondAlbumTitle] {
                for c in TestSetGuard.userAlbums(titled: title) where PHAsset.fetchAssets(in: c, options: nil).count == 0 {
                    try await PHPhotoLibrary.shared().performChanges { PHAssetCollectionChangeRequest.deleteAssetCollections([c] as NSArray) }
                    r.add("Removed album \"\(title)\".")
                }
            }
        } catch {
            r.add("Failed: \(error)")
        }
    }

    struct Variant {
        var favorite = false, hidden = false, secondAlbum = false
        init(index: Int) {
            // No hidden copies: PhotoKit can't see hidden items (ARCHITECTURE.md → Verified, test set).
            switch index % 6 {
            case 0: favorite = true
            case 2: secondAlbum = true
            case 3: favorite = true; secondAlbum = true
            default: break
            }
        }
        var note: String {
            [favorite ? "favorite" : nil, hidden ? "hidden" : nil, secondAlbum ? "also in \(TestSetGuard.secondAlbumTitle)" : nil]
                .compactMap { $0 }.joined(separator: ", ").ifEmpty("plain")
        }
    }

    static func album(_ title: String) async throws -> PHAssetCollection {
        if let existing = TestSetGuard.userAlbums(titled: title).first { return existing }
        let box = IDBox()
        try await PHPhotoLibrary.shared().performChanges {
            box.id = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
                .placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let id = box.id, let c = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [id], options: nil).firstObject else {
            throw CocoaError(.fileWriteUnknown)
        }
        return c
    }

    static func trim(_ src: URL, to out: URL, seconds: Double) async throws {
        let asset = AVURLAsset(url: src)
        let duration = try await asset.load(.duration)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw CocoaError(.fileWriteUnknown)
        }
        session.timeRange = CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, CMTime(seconds: seconds, preferredTimescale: 600)))
        session.metadata = try await asset.load(.metadata)
        try? FileManager.default.removeItem(at: out)
        try await session.export(to: out, as: .mov)
    }

    final class IDBox: @unchecked Sendable { var id: String? }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
