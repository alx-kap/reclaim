import Foundation
import Photos

/// M5: a test set for deleting from triage. Copies the originals of a few real items from the
/// Vision categories (documents, blurry) and screenshots into "Reclaim Test" as *new* items,
/// registered for `TestSetGuard`. The copies have the same pixels, so they land in the same
/// categories. The sources are only read. Launch: `--spike --clutter-test-set [--count N]`
/// (N per category, default 3).
public enum ClutterTestSet {
    public static func importSet(into r: SpikeReport, perCategory: Int = 3, registry: TestSetRegistry = .init(),
                                 status: @escaping @Sendable (String) -> Void) async {
        r.section("Import clutter test set into \"\(TestSetGuard.albumTitle)\"")
        let found: ClutterFinder.Result
        do {
            let assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets
            found = try await ClutterFinder(store: try SimilarityStore()).run(assets: assets)
        } catch { r.add("Setup: \(error)"); return }
        let registered = Set(((try? registry.load()) ?? []).flatMap { [$0.localIdentifier, $0.sourceIdentifier].compactMap { $0 } })
        var chosen: [(ClutterCategory, AssetRecord)] = []
        for c in [ClutterCategory.screenshots, .documents, .blurry] {
            let plain = (found.categories[c] ?? []).filter {
                !$0.isProtectedFromAutoSelection && !registered.contains($0.localIdentifier) && $0.knownBytes < 15_000_000
            }
            chosen += plain.prefix(perCategory).map { (c, $0) }
        }

        let work = ReclaimPaths.work.appending(path: "clutter-testset")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            let album = try await TestSetImporter.album(TestSetGuard.albumTitle)
            var made = 0
            for (n, (category, a)) in chosen.enumerated() {
                status("Copy \(n + 1) of \(chosen.count)")
                guard let source = ReplaceEngine.fetch(a.localIdentifier),
                      let res = PHAssetResource.assetResources(for: source).first(where: { $0.type == .photo }) else { continue }
                let file = work.appending(path: "\(n)-" + res.originalFilename)
                try? FileManager.default.removeItem(at: file)
                let opts = PHAssetResourceRequestOptions(); opts.isNetworkAccessAllowed = true
                try await PHAssetResourceManager.default().writeData(for: res, toFile: file, options: opts)
                let box = TestSetImporter.IDBox()
                try await PHPhotoLibrary.shared().performChanges {
                    let req = PHAssetCreationRequest.forAsset()
                    let o = PHAssetResourceCreationOptions(); o.originalFilename = "ReclaimClutter-\(n)-" + res.originalFilename
                    req.addResource(with: .photo, fileURL: file, options: o)
                    req.creationDate = source.creationDate
                    guard let p = req.placeholderForCreatedAsset else { return }
                    box.id = p.localIdentifier
                    PHAssetCollectionChangeRequest(for: album)?.addAssets([p] as NSArray)
                }
                try? FileManager.default.removeItem(at: file)
                guard let newID = box.id else { continue }
                try registry.add([.init(localIdentifier: newID, sourceIdentifier: a.localIdentifier, note: "clutter test, \(category.rawValue)")])
                let subtypes = ReplaceEngine.fetch(newID).map { AssetSubtypes(rawValue: $0.mediaSubtypes.rawValue) } ?? []
                r.add("\(category.title): copy \(n + 1), screenshot subtype on the copy: \(subtypes.contains(.screenshot))")
                made += 1
            }
            r.add("Created \(made) copies.")
        } catch {
            r.add("Stopped: \(error)")
        }
    }
}
