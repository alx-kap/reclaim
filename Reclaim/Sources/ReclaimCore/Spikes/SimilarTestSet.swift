import Foundation
import Photos

/// M4 step 6: a test set for removing similar photos. Copies the originals of a few real groups
/// (photo runs of 3–6 shots, and small duplicate-video groups) into "Reclaim Test" as *new*
/// items, registered for `TestSetGuard`. The sources are only read.
///
/// Copies are dated 50 years before their source so they form groups of their own: with the
/// source's date they would join the real photos' group, and removing them would then try to
/// carry albums to a real photo (which the guard refuses). One copy per group is a favorite and
/// one is also in "Reclaim Test B", to exercise the carry-over.
/// Launch: `--spike --similar-test-set [--count N]` (N photo groups, default 10).
public enum SimilarTestSet {
    public static let yearsBack = 50

    public static func importSet(into r: SpikeReport, photoGroups: Int = 10, videoGroups: Int = 3,
                                 registry: TestSetRegistry = .init(), status: @escaping @Sendable (String) -> Void) async {
        r.section("Import similar-photo test set into \"\(TestSetGuard.albumTitle)\"")
        let assets: [AssetRecord]
        let scored: [ScoredGroup]
        do {
            assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets
            let finder = SimilarityFinder(store: try SimilarityStore())
            scored = try await finder.scored(try await finder.run(assets: assets), assets: assets)
        } catch { r.add("Setup: \(error)"); return }
        let byID = Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) })
        let registered = Set(((try? registry.load()) ?? []).compactMap(\.sourceIdentifier))

        // Small, plain groups: nothing protected, nothing already copied, modest sizes.
        func plain(_ g: ScoredGroup, maxBytes: Int64) -> Bool {
            !g.picks.contains(where: \.isProtected) && !g.group.assetIDs.contains(where: registered.contains)
                && g.group.assetIDs.allSatisfy { (byID[$0]?.knownBytes ?? .max) <= maxBytes }
        }
        let photos = scored.filter { $0.group.kind == .photos && (3...6).contains($0.group.assetIDs.count) && plain($0, maxBytes: 15_000_000) }
        let step = max(1, photos.count / photoGroups)
        let chosenPhotos = photos.enumerated().filter { $0.offset % step == 0 }.prefix(photoGroups).map(\.element)
        let chosenVideos = scored.filter { $0.group.kind == .videos && plain($0, maxBytes: 25_000_000) }.prefix(videoGroups)

        let work = ReclaimPaths.work.appending(path: "similar-testset")
        try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        do {
            let main = try await TestSetImporter.album(TestSetGuard.albumTitle)
            let second = try await TestSetImporter.album(TestSetGuard.secondAlbumTitle)
            var made = 0
            for (n, g) in (chosenPhotos + chosenVideos).enumerated() {
                status("Group \(n + 1) of \(chosenPhotos.count + chosenVideos.count)")
                for (i, id) in g.group.assetIDs.enumerated() {
                    guard let source = ReplaceEngine.fetch(id) else { continue }
                    let kind: PHAssetResourceType = source.mediaType == .video ? .video : .photo
                    guard let res = PHAssetResource.assetResources(for: source).first(where: { $0.type == kind }) else { continue }
                    let file = work.appending(path: "\(n)-\(i)-" + res.originalFilename)
                    try? FileManager.default.removeItem(at: file)
                    let opts = PHAssetResourceRequestOptions(); opts.isNetworkAccessAllowed = true
                    try await PHAssetResourceManager.default().writeData(for: res, toFile: file, options: opts)
                    let favorite = i == 1, alsoB = i == 2
                    let box = TestSetImporter.IDBox()
                    try await PHPhotoLibrary.shared().performChanges {
                        let req = PHAssetCreationRequest.forAsset()
                        let o = PHAssetResourceCreationOptions(); o.originalFilename = "ReclaimSimilar-\(n)-\(i)-" + res.originalFilename
                        req.addResource(with: kind, fileURL: file, options: o)
                        req.creationDate = source.creationDate.flatMap { Calendar.current.date(byAdding: .year, value: -yearsBack, to: $0) }
                        req.location = source.location
                        req.isFavorite = favorite
                        guard let p = req.placeholderForCreatedAsset else { return }
                        box.id = p.localIdentifier
                        PHAssetCollectionChangeRequest(for: main)?.addAssets([p] as NSArray)
                        if alsoB { PHAssetCollectionChangeRequest(for: second)?.addAssets([p] as NSArray) }
                    }
                    try? FileManager.default.removeItem(at: file)
                    guard let newID = box.id else { continue }
                    try registry.add([.init(localIdentifier: newID, sourceIdentifier: id,
                                            note: ["similar test", favorite ? "favorite" : nil, alsoB ? "also in \(TestSetGuard.secondAlbumTitle)" : nil]
                                                .compactMap { $0 }.joined(separator: ", "))])
                    made += 1
                }
                r.add("\(g.group.kind.rawValue) group \(n + 1): \(g.group.assetIDs.count) copies")
            }
            r.add("Created \(made) copies in \(chosenPhotos.count) photo groups and \(chosenVideos.count) video groups.")
        } catch {
            r.add("Stopped: \(error)")
        }
    }
}
