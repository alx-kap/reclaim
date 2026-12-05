import Foundation

/// A set of Photos items that show (nearly) the same thing: a run of similar photos, or
/// copies of one video. Members are in capture order. Which one to keep is decided later
/// (scoring, M4 step 2); this is only the grouping.
public struct SimilarGroup: Sendable, Hashable, Identifiable, Codable {
    public enum Kind: String, Sendable, Codable { case photos, videos }
    public var kind: Kind
    public var assetIDs: [String]
    public var id: String { kind.rawValue + ":" + (assetIDs.first ?? "") }

    public init(kind: Kind, assetIDs: [String]) {
        self.kind = kind
        self.assetIDs = assetIDs
    }
}

/// Runs of similar photos (docs/PLAN.md → M4, ARCHITECTURE.md → Similarity). Pure.
public enum SimilarRuns {
    /// Longest gap between neighbouring shots of one run.
    public static let maxGap: TimeInterval = 10
    /// Neighbour feature-print distance above which a run is split (survey: 0.4–0.5 works).
    public static let defaultThreshold = 0.45

    /// Own-library photos with a date; screenshots and hidden items are left out (hidden items
    /// are never shown in a review grid).
    public static func isEligible(_ a: AssetRecord) -> Bool {
        a.source == .userLibrary && a.mediaKind == .image && a.creationDate != nil
            && !a.isHidden && !a.subtypes.contains(.screenshot)
    }

    /// Photos taken ≤ `maxGap` apart with the same shape, in capture order; runs of 2 or more.
    public static func runs(_ assets: [AssetRecord], maxGap: TimeInterval = maxGap) -> [[AssetRecord]] {
        let sorted = assets.filter(isEligible).sorted {
            ($0.creationDate!, $0.localIdentifier) < ($1.creationDate!, $1.localIdentifier)
        }
        var out: [[AssetRecord]] = []
        var cur: [AssetRecord] = []
        for a in sorted {
            if let last = cur.last, a.creationDate!.timeIntervalSince(last.creationDate!) <= maxGap, sameShape(a, last) {
                cur.append(a)
            } else {
                if cur.count > 1 { out.append(cur) }
                cur = [a]
            }
        }
        if cur.count > 1 { out.append(cur) }
        return out
    }

    /// Same aspect ratio, either orientation.
    public static func sameShape(_ a: AssetRecord, _ b: AssetRecord) -> Bool {
        guard a.pixelWidth > 0, a.pixelHeight > 0, b.pixelWidth > 0, b.pixelHeight > 0 else { return false }
        return a.pixelWidth * b.pixelHeight == a.pixelHeight * b.pixelWidth
            || a.pixelWidth * b.pixelWidth == a.pixelHeight * b.pixelHeight
    }

    /// Splits a run where neighbours are further apart than `threshold` (or can't be compared),
    /// or where a shot has drifted more than `maxDrift` from its part's first shot (a slow pan or
    /// a scene that changes a little each shot); keeps the parts with 2 or more members.
    public static func split<T>(_ run: [T], threshold: Double, maxDrift: Double? = nil, distance: (T, T) -> Double?) -> [[T]] {
        var out: [[T]] = []
        var cur: [T] = []
        for item in run {
            if let last = cur.last {
                let tooFar = (distance(last, item) ?? .infinity) > threshold
                let drifted = maxDrift.map { (distance(cur[0], item) ?? .infinity) > $0 } ?? false
                if tooFar || drifted {
                    if cur.count > 1 { out.append(cur) }
                    cur = []
                }
            }
            cur.append(item)
        }
        if cur.count > 1 { out.append(cur) }
        return out
    }
}

/// Copies of one video stored more than once (re-saved, re-downloaded). Pure parts.
public enum DuplicateVideos {
    /// Shortest video considered: very short clips share lengths by chance too often.
    public static let minDuration: TimeInterval = 1

    public static func isEligible(_ a: AssetRecord) -> Bool {
        a.source == .userLibrary && a.mediaKind == .video && !a.isHidden && a.duration >= minDuration
    }

    struct Key: Hashable { let tenths: Int, long: Int, short: Int }

    /// Groups of 2+ videos with the same length (to 0.1 s) and frame size, either orientation.
    /// Only candidates: most are unrelated clips (the survey found 459 groups, 13 real).
    public static func candidates(_ assets: [AssetRecord]) -> [[AssetRecord]] {
        Dictionary(grouping: assets.filter(isEligible)) {
            Key(tenths: Int(($0.duration * 10).rounded()), long: max($0.pixelWidth, $0.pixelHeight),
                short: min($0.pixelWidth, $0.pixelHeight))
        }
        .values
        .filter { $0.count > 1 }
        .map { $0.sorted { ($0.creationDate ?? .distantPast, $0.localIdentifier) < ($1.creationDate ?? .distantPast, $1.localIdentifier) } }
        .sorted { $0[0].localIdentifier < $1[0].localIdentifier }
    }

    /// Two frames are the same picture (the M2 "same picture" test: correlation and dHash).
    public static func sameFrame(_ a: PixelSignature, _ b: PixelSignature) -> Bool {
        a.correlation(b) >= 0.98 && a.hashDistance(b) <= 8
    }

    /// The poster frames agree and so do the frames from the middle of the clip. A matching
    /// poster frame alone isn't proof (ride clips that start on the same frame).
    public static func isDuplicate(poster: (PixelSignature, PixelSignature), middle: (PixelSignature, PixelSignature)?) -> Bool {
        guard sameFrame(poster.0, poster.1), let middle else { return false }
        return sameFrame(middle.0, middle.1)
    }

    /// Connected parts of the "same" relation over `count` items; parts of 2 or more, each in
    /// index order.
    public static func clusters(count: Int, same: (Int, Int) -> Bool) -> [[Int]] {
        var parent = Array(0..<count)
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i { parent[i] = parent[parent[i]]; i = parent[i] }
            return i
        }
        for i in 0..<count { for j in (i + 1)..<count where same(i, j) {
            let (a, b) = (root(i), root(j))
            if a != b { parent[max(a, b)] = min(a, b) }
        } }
        return Dictionary(grouping: 0..<count, by: root).values.filter { $0.count > 1 }.map { $0.sorted() }
            .sorted { $0[0] < $1[0] }
    }
}
