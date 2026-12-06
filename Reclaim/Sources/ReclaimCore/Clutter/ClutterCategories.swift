import Foundation

/// The clutter categories of M5: kinds of items people usually don't need to keep.
public enum ClutterCategory: String, CaseIterable, Sendable, Codable, Identifiable {
    case screenshots, screenRecordings, documents, blurry, largeVideos
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .screenshots: "Screenshots"
        case .screenRecordings: "Screen Recordings"
        case .documents: "Documents & Receipts"
        case .blurry: "Blurry & Accidental"
        case .largeVideos: "Large Videos"
        }
    }

    /// Needs the Vision pass (`ClutterAnalyzer`); the others come from PhotoKit metadata.
    public var needsAnalysis: Bool { self == .documents || self == .blurry }
}

/// Thresholds for the categories (calibrated on the author's library, ARCHITECTURE.md → Clutter).
public struct ClutterRules: Sendable, Equatable {
    public var largeVideoBytes: Int64 = 500_000_000
    /// Blurry: the sharpest tile's Laplacian variance below this (library p1 is ~220)…
    public var blurSharpness: Double = 100
    /// …and Vision's aesthetics score below this (library p10 is ~0.29).
    public var blurAesthetics: Double = -0.3
    /// Accidental (pocket, lens-covered) shots: nearly black, and not a nice photo.
    public var darkBrightness: Double = 0.015
    public var darkAesthetics: Double = 0
    public init() {}
}

/// Sorts library items into clutter categories (pure).
public enum ClutterSorter {
    /// Hidden items, favorites and items that aren't the person's own (shared albums) are never
    /// clutter. Edited items and album items stay in: they're shown, and the person decides.
    public static func isEligible(_ a: AssetRecord) -> Bool {
        a.source == .userLibrary && !a.isHidden && !a.isFavorite
    }

    /// Photos the Vision pass has to look at.
    public static func needsAnalysis(_ a: AssetRecord) -> Bool {
        isEligible(a) && a.mediaKind == .image && !a.subtypes.contains(.screenshot)
    }

    /// The one category an item falls in, if any (first match in the order of `ClutterCategory`).
    public static func category(of a: AssetRecord, features: ClutterFeatures?, rules: ClutterRules = .init()) -> ClutterCategory? {
        guard isEligible(a) else { return nil }
        switch a.mediaKind {
        case .image:
            if a.subtypes.contains(.screenshot) { return .screenshots }
            guard let f = features else { return nil }
            if f.isUtility { return .documents }
            if isBlurry(f, rules: rules) { return .blurry }
            return nil
        case .video:
            if a.subtypes.contains(.screenRecording) { return .screenRecordings }
            if a.knownBytes >= rules.largeVideoBytes { return .largeVideos }
            return nil
        default:
            return nil
        }
    }

    public static func isBlurry(_ f: ClutterFeatures, rules: ClutterRules = .init()) -> Bool {
        if f.sharpness < rules.blurSharpness && (f.aesthetics ?? 0) < rules.blurAesthetics { return true }
        return f.brightness < rules.darkBrightness && (f.aesthetics ?? 0) < rules.darkAesthetics
    }

    /// Every category with its items, newest first (large videos: largest first).
    public static func sort(_ assets: [AssetRecord], features: [String: ClutterFeatures],
                            rules: ClutterRules = .init()) -> [ClutterCategory: [AssetRecord]] {
        var out: [ClutterCategory: [AssetRecord]] = [:]
        for a in assets {
            if let c = category(of: a, features: features[a.localIdentifier], rules: rules) { out[c, default: []].append(a) }
        }
        for (c, xs) in out {
            out[c] = c == .largeVideos
                ? xs.sorted { ($0.knownBytes, $0.localIdentifier) > ($1.knownBytes, $1.localIdentifier) }
                : xs.sorted { ($0.creationDate ?? .distantPast, $0.localIdentifier) > ($1.creationDate ?? .distantPast, $1.localIdentifier) }
        }
        return out
    }
}

/// Finds the clutter categories in the library (M5 step 1). Read-only: renders ~512 px images
/// through PhotoKit for photos the cache doesn't know yet, and caches the measurements.
public struct ClutterFinder: Sendable {
    public struct Progress: Sendable {
        public var done: Int
        public var total: Int
    }

    public struct Result: Sendable {
        public var categories: [ClutterCategory: [AssetRecord]]
        public var features: [String: ClutterFeatures]
        /// Photos that couldn't be rendered (left out of the Vision categories).
        public var failed: Int
    }

    let store: SimilarityStore
    let width = 8

    public init(store: SimilarityStore) { self.store = store }

    public func run(assets: [AssetRecord], rules: ClutterRules = .init(),
                    progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> Result {
        let photos = assets.filter(ClutterSorter.needsAnalysis)
        var features = try store.clutterFeatures(for: photos)
        let missing = photos.filter { features[$0.localIdentifier] == nil }
        let cached = photos.count - missing.count
        progress(Progress(done: cached, total: photos.count))
        let computed = try await SimilarityFinder.concurrentMap(missing, width: width) { a -> (String, ClutterFeatures?) in
            guard let img = try? await FeaturePrints.image(ofAsset: a.localIdentifier, side: ClutterAnalyzer.side),
                  let f = try? await ClutterAnalyzer.features(of: img) else { return (a.localIdentifier, nil) }
            try? store.save(a, clutter: f)
            return (a.localIdentifier, f)
        } onEach: { n in
            progress(Progress(done: cached + n, total: photos.count))
        }
        var failed = 0
        for (id, f) in computed { if let f { features[id] = f } else { failed += 1 } }
        return Result(categories: ClutterSorter.sort(assets, features: features, rules: rules), features: features, failed: failed)
    }
}
