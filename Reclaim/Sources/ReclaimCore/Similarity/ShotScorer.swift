import Foundation

/// One member of a scored group.
public struct ShotPick: Sendable, Hashable, Identifiable {
    public enum Reason: String, Sendable, Hashable, Codable, CaseIterable {
        case favorite, yourPick, edited, inAlbum
        case sharpest, eyesOpen, bestFaces, bestLooking, bestExposure
        case largest, bestOverall

        /// Chip text in the UI.
        public var label: String {
            switch self {
            case .favorite: "Favorite"
            case .yourPick: "Your pick"
            case .edited: "Edited"
            case .inAlbum: "In an album"
            case .sharpest: "Sharpest"
            case .eyesOpen: "Eyes open"
            case .bestFaces: "Best faces"
            case .bestLooking: "Best looking"
            case .bestExposure: "Best light"
            case .largest: "Best quality"
            case .bestOverall: "Best overall"
            }
        }

        /// Reasons that come from the person's own choices, not from scoring.
        public var isPrior: Bool { [.favorite, .yourPick, .edited, .inAlbum].contains(self) }
    }

    public var assetID: String
    /// 0…1 within the group; only comparable inside it.
    public var score: Double
    /// Why it stands out (for the keeper: why it was picked).
    public var reasons: [Reason]
    /// Kept by default. Every other member is proposed for removal.
    public var isKeeper: Bool
    /// Favorite, edited, in an album or a burst pick: never proposed for removal (CLAUDE.md).
    public var isProtected: Bool
    public var id: String { assetID }
}

/// A group with its members ranked best first.
public struct ScoredGroup: Sendable, Hashable, Identifiable {
    public var group: SimilarGroup
    public var picks: [ShotPick]
    public var id: String { group.id }
    public var keepers: [ShotPick] { picks.filter(\.isKeeper) }
    /// Proposed for removal: not kept and not protected.
    public var proposed: [ShotPick] { picks.filter { !$0.isKeeper && !$0.isProtected } }
    /// The pick won by a hair (top two scores within 0.02) and wasn't decided by the person's
    /// own choices: the shots are about equally good.
    public var isCloseCall: Bool {
        guard group.kind == .photos, !picks.contains(where: \.isProtected) else { return false }
        let s = picks.map(\.score).sorted(by: >)
        return s.count > 1 && s[0] - s[1] < 0.02
    }
}

/// Picks the best shot of a group (docs/PLAN.md → M4 step 2). Pure: features in, ranking out.
///
/// Rules, in order:
/// 1. The person's own choices win. If any member is a favorite, burst pick, edited or in an
///    album, those members are the keepers and nothing else is kept.
/// 2. Otherwise the highest score is kept. Score = weighted sharpness (relative to the group's
///    sharpest), faces (capture quality, eyes open, not cut off), aesthetics and exposure.
/// 3. Ties: more pixels, then the later shot (people tend to keep shooting until it's right).
public enum ShotScorer {
    public struct Weights: Sendable {
        public var sharpness = 0.35, faceQuality = 0.15, eyes = 0.15, aesthetics = 0.25, exposure = 0.10
        /// Used when nobody in the group has a face.
        public var noFaces = (sharpness: 0.45, aesthetics: 0.40, exposure: 0.15)
        public init() {}
    }

    /// Eye opening below this counts as closed (ShotFeatures.Face.eyeOpening).
    /// Looking down and sunglasses measure 0.12–0.15, so the line sits below them.
    public static let closedEyes = 0.11

    public static func isProtected(_ a: AssetRecord) -> Bool {
        a.isProtectedFromAutoSelection || a.burstSelection.contains(.userPick)
    }

    static func priorReasons(_ a: AssetRecord) -> [ShotPick.Reason] {
        var r: [ShotPick.Reason] = []
        if a.isFavorite { r.append(.favorite) }
        if a.burstSelection.contains(.userPick) { r.append(.yourPick) }
        if a.hasAdjustments { r.append(.edited) }
        if a.userAlbumCount > 0 { r.append(.inAlbum) }
        return r
    }

    // MARK: Photos

    public static func score(_ group: SimilarGroup, assets: [String: AssetRecord], features: [String: ShotFeatures],
                             weights: Weights = Weights()) -> ScoredGroup {
        let members = group.assetIDs.compactMap { assets[$0] }
        let fs = members.map { features[$0.localIdentifier] }
        let n = members.count

        // Components, each 0…1. Sharpness is relative to the group's sharpest shot (its scale
        // depends on the scene); the others are on their own 0…1 scale, so small differences
        // stay small.
        let maxSharp = fs.compactMap { $0?.sharpness }.max() ?? 0
        let sharp = fs.map { f in f.map { maxSharp > 0 ? $0.sharpness / maxSharp : 0 } ?? 0 }
        let aesth = fs.map { f in f?.aesthetics.map { ($0 + 1) / 2 } ?? 0.5 }
        let exposure = fs.map { f in f.map { 1 - min(1, 4 * ($0.highlights + $0.shadows)) } ?? 0 }
        let anyFaces = fs.contains { !($0?.faces.isEmpty ?? true) }
        let faceQ = fs.map { f -> Double in
            guard let f else { return 0 }
            guard !f.faces.isEmpty else { return 0.3 }   // someone looked away / left the frame
            let q = f.faces.map { $0.quality ?? 0.5 }.reduce(0, +) / Double(f.faces.count)
            return f.faces.contains(where: \.isCutOff) ? q * 0.7 : q
        }
        let eyes = fs.map { f -> Double in
            guard let f, !f.faces.isEmpty else { return 0.5 }
            let known = f.faces.compactMap(\.eyeOpening)
            guard !known.isEmpty else { return 0.5 }
            return Double(known.filter { $0 >= closedEyes }.count) / Double(known.count)
        }

        var scores = (0..<n).map { i -> Double in
            guard fs[i] != nil else { return 0 }
            if anyFaces {
                return weights.sharpness * sharp[i] + weights.faceQuality * faceQ[i] + weights.eyes * eyes[i]
                    + weights.aesthetics * aesth[i] + weights.exposure * exposure[i]
            }
            return weights.noFaces.sharpness * sharp[i] + weights.noFaces.aesthetics * aesth[i] + weights.noFaces.exposure * exposure[i]
        }
        // Tie-breakers, too small to override a real difference.
        let pixels = members.map { Double($0.pixelWidth * $0.pixelHeight) }
        let maxPixels = pixels.max() ?? 1
        for i in 0..<n { scores[i] += 0.01 * (pixels[i] / max(1, maxPixels)) + 0.002 * Double(i) / Double(max(1, n - 1)) }

        // Reasons: who stands out on what (by a clear margin).
        var reasons = members.map(priorReasons)
        func leader(_ values: [Double?], margin: Double, relative: Bool = false) -> Int? {
            let idx = values.indices.filter { values[$0] != nil }.sorted { values[$0]! > values[$1]! }
            guard let top = idx.first else { return nil }
            guard idx.count > 1 else { return nil }
            let a = values[top]!, b = values[idx[1]]!
            return (relative ? a >= b * (1 + margin) : a - b >= margin) ? top : nil
        }
        if let i = leader(fs.map { $0?.sharpness }, margin: 0.15, relative: true) { reasons[i].append(.sharpest) }
        if anyFaces {
            // Only a measured closed eye counts; a shot without faces or readable eyes doesn't.
            let someClosed = fs.contains { $0?.faces.contains { ($0.eyeOpening ?? 1) < closedEyes } == true }
            if someClosed { for i in 0..<n where eyes[i] == 1 && fs[i]?.faces.isEmpty == false { reasons[i].append(.eyesOpen) } }
            if let i = leader(faceQ.map(Optional.some), margin: 0.05) { reasons[i].append(.bestFaces) }
        }
        if let i = leader(fs.map { $0?.aesthetics }, margin: 0.08) { reasons[i].append(.bestLooking) }
        if let i = leader(exposure.map(Optional.some), margin: 0.08) { reasons[i].append(.bestExposure) }

        // Keepers.
        let protected = members.map(isProtected)
        var keep = protected
        if !protected.contains(true) {
            let best = scores.indices.max { (scores[$0], $0) < (scores[$1], $1) } ?? 0
            keep[best] = true
        }

        // A keeper picked by score always says why.
        for i in 0..<n where keep[i] && !protected[i] && reasons[i].isEmpty { reasons[i].append(.bestOverall) }

        let picks = (0..<n).map { i in
            ShotPick(assetID: members[i].localIdentifier, score: min(1, scores[i]), reasons: reasons[i],
                     isKeeper: keep[i], isProtected: protected[i])
        }
        // Keepers first, then by score.
        let ranked = picks.enumerated().sorted { a, b in
            if a.element.isKeeper != b.element.isKeeper { return a.element.isKeeper }
            return (a.element.score, -a.offset) > (b.element.score, -b.offset)
        }.map(\.element)
        return ScoredGroup(group: group, picks: ranked)
    }

    // MARK: Videos

    /// Copies of one video: keep the person's own choices if any, else the best copy (most
    /// pixels, then the biggest file, then the oldest).
    public static func score(videos group: SimilarGroup, assets: [String: AssetRecord]) -> ScoredGroup {
        let members = group.assetIDs.compactMap { assets[$0] }
        let protected = members.map(isProtected)
        let ranked = members.indices.sorted { a, b in
            let x = members[a], y = members[b]
            let px = x.pixelWidth * x.pixelHeight, py = y.pixelWidth * y.pixelHeight
            if px != py { return px > py }
            if x.knownBytes != y.knownBytes { return x.knownBytes > y.knownBytes }
            return (x.creationDate ?? .distantFuture) < (y.creationDate ?? .distantFuture)
        }
        var keep = protected
        if !protected.contains(true), let best = ranked.first { keep[best] = true }
        let picks = ranked.enumerated().map { rank, i in
            var reasons = priorReasons(members[i])
            if rank == 0 && !protected.contains(true) { reasons.append(.largest) }
            return ShotPick(assetID: members[i].localIdentifier, score: 1 - Double(rank) / Double(max(1, members.count)),
                            reasons: reasons, isKeeper: keep[i], isProtected: protected[i])
        }
        return ScoredGroup(group: group, picks: picks.sorted { $0.isKeeper && !$1.isKeeper })
    }
}
