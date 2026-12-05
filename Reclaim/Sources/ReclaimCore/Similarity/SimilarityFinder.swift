import AVFoundation
import CoreGraphics
import Foundation

/// Finds runs of similar photos and duplicate videos in the library (M4 step 1). Read-only:
/// renders small images through PhotoKit (downloading small derivatives from iCloud when
/// needed) and caches what it computes in `SimilarityStore`. Cancellable, reports progress.
public struct SimilarityFinder: Sendable {
    public struct Result: Sendable {
        public var photoGroups: [SimilarGroup]
        public var videoGroups: [SimilarGroup]
        /// Items that couldn't be rendered (left out of groups).
        public var failed: Int
        /// Diagnostics for the survey: neighbour distances inside photo runs, and middle-frame
        /// correlations of video pairs whose poster frames matched.
        public var neighbourDistances: [Double] = []
        public var middleCorrelations: [Double] = []
    }

    public struct Progress: Sendable {
        public enum Phase: String, Sendable { case photos, videos, scoring }
        public var phase: Phase
        public var done: Int
        public var total: Int
    }

    let store: SimilarityStore
    /// Renders at a time (survey: 8 keeps PhotoKit busy without stalling).
    let width = 8
    static let side: CGFloat = 256

    public init(store: SimilarityStore) { self.store = store }

    /// The library as the person sees it: Reclaim's own test albums ("Reclaim Test", "Reclaim
    /// Trial") don't count as albums, so a test copy isn't protected just for being a test copy.
    public static func discountingScaffolding(_ assets: [AssetRecord], membership: [String: Int] = TestSetGuard.scaffoldingMembership()) -> [AssetRecord] {
        guard !membership.isEmpty else { return assets }
        return assets.map { a in
            guard let n = membership[a.localIdentifier] else { return a }
            var a = a
            a.userAlbumCount = max(0, a.userAlbumCount - n)
            return a
        }
    }

    public func run(assets: [AssetRecord], threshold: Double = SimilarRuns.defaultThreshold,
                    progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> Result {
        let (photoGroups, distances, failedPhotos) = try await photos(assets, threshold: threshold, progress: progress)
        let (videoGroups, middle, failedVideos) = try await videos(assets, progress: progress)
        return Result(photoGroups: photoGroups, videoGroups: videoGroups, failed: failedPhotos + failedVideos,
                      neighbourDistances: distances, middleCorrelations: middle)
    }

    // MARK: Photos

    func photos(_ assets: [AssetRecord], threshold: Double,
                progress: @escaping @Sendable (Progress) -> Void) async throws -> ([SimilarGroup], [Double], Int) {
        let runs = SimilarRuns.runs(assets)
        let members = runs.flatMap { $0 }
        var entries = try store.entries(for: members)
        let missing = members.filter { entries[$0.localIdentifier]?.print == nil }
        let cached = members.count - missing.count
        progress(Progress(phase: .photos, done: cached, total: members.count))
        let computed = try await Self.concurrentMap(missing, width: width) { a -> (String, SimilarityStore.Entry?) in
            guard let img = try? await FeaturePrints.image(ofAsset: a.localIdentifier, side: Self.side),
                  let print = try? FeaturePrints.print(img) else { return (a.localIdentifier, nil) }
            let e = SimilarityStore.Entry(print: print, signature: PixelSignature(img))
            try? store.save(a, e)
            return (a.localIdentifier, e)
        } onEach: { n in
            progress(Progress(phase: .photos, done: cached + n, total: members.count))
        }
        var failed = 0
        for (id, e) in computed { if let e { entries[id] = e } else { failed += 1 } }

        var distances: [Double] = []
        var groups: [SimilarGroup] = []
        for run in runs {
            func distance(_ a: AssetRecord, _ b: AssetRecord) -> Double? {
                guard let pa = entries[a.localIdentifier]?.print, let pb = entries[b.localIdentifier]?.print else { return nil }
                return pa.distance(to: pb)
            }
            for (a, b) in zip(run, run.dropFirst()) { if let d = distance(a, b) { distances.append(d) } }
            for part in SimilarRuns.split(run, threshold: threshold, distance: distance) {
                groups.append(SimilarGroup(kind: .photos, assetIDs: part.map(\.localIdentifier)))
            }
        }
        return (groups, distances, failed)
    }

    // MARK: Scoring

    /// Shot features for every photo in `groups` (cached; missing ones measured on ~1024 px renders).
    public func features(for groups: [SimilarGroup], assets: [String: AssetRecord],
                         progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> [String: ShotFeatures] {
        let members = groups.filter { $0.kind == .photos }.flatMap(\.assetIDs).compactMap { assets[$0] }
        var out = try store.features(for: members)
        let missing = members.filter { out[$0.localIdentifier] == nil }
        let cached = members.count - missing.count
        progress(Progress(phase: .scoring, done: cached, total: members.count))
        let computed = try await Self.concurrentMap(missing, width: width) { a -> (String, ShotFeatures?) in
            guard let img = try? await FeaturePrints.image(ofAsset: a.localIdentifier, side: ShotAnalyzer.side),
                  let f = try? await ShotAnalyzer.features(of: img) else { return (a.localIdentifier, nil) }
            try? store.save(a, features: f)
            return (a.localIdentifier, f)
        } onEach: { n in
            progress(Progress(phase: .scoring, done: cached + n, total: members.count))
        }
        for (id, f) in computed { if let f { out[id] = f } }
        return out
    }

    /// Groups found by `run`, scored and ranked (biggest saving first is up to the caller).
    public func scored(_ result: Result, assets: [AssetRecord],
                       progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> [ScoredGroup] {
        let byID = Dictionary(assets.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        let features = try await self.features(for: result.photoGroups, assets: byID, progress: progress)
        return result.photoGroups.map { ShotScorer.score($0, assets: byID, features: features) }
            + result.videoGroups.map { ShotScorer.score(videos: $0, assets: byID) }
    }

    // MARK: Videos

    func videos(_ assets: [AssetRecord],
                progress: @escaping @Sendable (Progress) -> Void) async throws -> ([SimilarGroup], [Double], Int) {
        let candidates = DuplicateVideos.candidates(assets)
        let members = candidates.flatMap { $0 }
        var entries = try store.entries(for: members)
        var failed = 0

        // Poster frames for every candidate.
        let needPoster = members.filter { entries[$0.localIdentifier]?.signature == nil }
        let posters = try await Self.concurrentMap(needPoster, width: width) { a -> (AssetRecord, PixelSignature?) in
            let sig = (try? await FeaturePrints.image(ofAsset: a.localIdentifier, side: Self.side)).flatMap { PixelSignature($0) }
            return (a, sig)
        } onEach: { n in
            progress(Progress(phase: .videos, done: n, total: needPoster.count))
        }
        for (a, sig) in posters {
            guard let sig else { failed += 1; continue }
            var e = entries[a.localIdentifier] ?? .init()
            e.signature = sig
            entries[a.localIdentifier] = e
            try? store.save(a, e)
        }

        // Middle frames only for videos whose poster frame matched another's.
        func poster(_ a: AssetRecord) -> PixelSignature? { entries[a.localIdentifier]?.signature }
        var posterMatched: [AssetRecord] = []
        for g in candidates {
            for i in g.indices { for j in g.indices where j > i {
                if let a = poster(g[i]), let b = poster(g[j]), DuplicateVideos.sameFrame(a, b) {
                    posterMatched.append(contentsOf: [g[i], g[j]])
                }
            } }
        }
        let needMiddle = Array(Set(posterMatched.map(\.localIdentifier)))
            .compactMap { id in posterMatched.first { $0.localIdentifier == id } }
            .filter { entries[$0.localIdentifier]?.middleSignature == nil }
        let middles = try await Self.concurrentMap(needMiddle, width: 4) { a -> (AssetRecord, PixelSignature?) in
            (a, await Self.middleFrame(a).flatMap { PixelSignature($0) })
        } onEach: { n in
            progress(Progress(phase: .videos, done: n, total: needMiddle.count))
        }
        for (a, sig) in middles {
            guard let sig else { failed += 1; continue }
            var e = entries[a.localIdentifier] ?? .init()
            e.middleSignature = sig
            entries[a.localIdentifier] = e
            try? store.save(a, e)
        }

        var middleCorrelations: [Double] = []
        var groups: [SimilarGroup] = []
        for g in candidates {
            let parts = DuplicateVideos.clusters(count: g.count) { i, j in
                guard let pa = poster(g[i]), let pb = poster(g[j]) else { return false }
                let ma = entries[g[i].localIdentifier]?.middleSignature, mb = entries[g[j].localIdentifier]?.middleSignature
                if DuplicateVideos.sameFrame(pa, pb), let ma, let mb { middleCorrelations.append(ma.correlation(mb)) }
                return DuplicateVideos.isDuplicate(poster: (pa, pb), middle: ma.flatMap { a in mb.map { (a, $0) } })
            }
            for part in parts { groups.append(SimilarGroup(kind: .videos, assetIDs: part.map { g[$0].localIdentifier })) }
        }
        return (groups, middleCorrelations, failed)
    }

    /// A frame from the middle of the video, from Photos' medium-quality stream (the original
    /// is usually only in iCloud; this avoids downloading it).
    static func middleFrame(_ a: AssetRecord) async -> CGImage? {
        guard let av = try? await PhotosVideo.asset(a.localIdentifier, preview: true) else { return nil }
        let gen = AVAssetImageGenerator(asset: av)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: side, height: side)
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        gen.requestedTimeToleranceBefore = tolerance
        gen.requestedTimeToleranceAfter = tolerance
        return try? await gen.image(at: CMTime(seconds: a.duration / 2, preferredTimescale: 600)).image
    }

    /// Maps `items` with at most `width` tasks at a time; throws CancellationError when cancelled.
    static func concurrentMap<T: Sendable, R: Sendable>(_ items: [T], width: Int, _ body: @escaping @Sendable (T) async -> R,
                                                         onEach: (Int) -> Void) async throws -> [R] {
        try await withThrowingTaskGroup(of: R.self) { group in
            var out: [R] = []
            out.reserveCapacity(items.count)
            var next = 0
            for _ in 0..<min(width, items.count) {
                let item = items[next]; next += 1
                group.addTask { await body(item) }
            }
            while let r = try await group.next() {
                try Task.checkCancellation()
                out.append(r)
                if out.count % 50 == 0 || out.count == items.count { onEach(out.count) }
                if next < items.count {
                    let item = items[next]; next += 1
                    group.addTask { await body(item) }
                }
            }
            return out
        }
    }
}
