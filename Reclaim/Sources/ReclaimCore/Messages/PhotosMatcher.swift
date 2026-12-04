import CoreGraphics
import Foundation

/// "Already in Photos" (M2 task 2): for each image/video attachment on this Mac, decides
/// whether the same picture or video is in the Photos library. Read-only for Messages and
/// Photos. Candidates come from `PhotosMatch` (size, capture time, message date, shape); the
/// decision is a pixel check (`PixelSignature`), thresholds from the M2 spike
/// (ARCHITECTURE.md → Verified → Already in Photos). Results are recomputed on every run;
/// the expensive parts (file facts, renders) are cached in `MatchStore`.
public struct PhotosMatcher: Sendable {
    public enum Method: String, Sendable, Codable, CaseIterable {
        /// Same file size as the Photos original, and the pixels agree (or, for a video not on
        /// this Mac, size and duration agree).
        case identicalFile
        /// A different file of the same picture (re-encoded or resized by Messages).
        case samePicture
        /// A video whose first frame matches the Photos original's.
        case sameVideoFrame
        /// A video with the same capture time (to the second, with zone) and duration; the
        /// Photos original isn't on this Mac to compare frames.
        case sameVideoMetadata
    }

    public struct Match: Sendable, Codable, Hashable {
        public var attachmentRowID: Int64
        public var assetID: String
        public var method: Method
        public var correlation: Double?
        /// 128 px correlation (same-picture matches only).
        public var fineCorrelation: Double?
    }

    public struct Progress: Sendable {
        public var done: Int
        public var total: Int
        public var matched: Int
    }

    public struct Rules: Sendable {
        public var imageCorrelation = 0.995
        public var imageHash = 6
        /// Same byte size is strong evidence already; the pixels only need to agree roughly.
        public var identicalFileCorrelation = 0.98
        /// Second check for same-picture matches, at 128 px.
        public var fineCorrelation = 0.985
        public var videoCorrelation = 0.98
        public var videoHash = 10
        public var renderSide: CGFloat = 512
        public var concurrency = 6
        public var candidates = PhotosMatch.Rules()
        public init() {}
    }

    /// One compared pair, for spikes.
    public struct Comparison: Sendable {
        public var kind: AttachmentFacts.Kind
        public var evidence: PhotosMatch.Evidence
        public var correlation: Double?
        public var hash: Int?
        public var usedVideoFrame: Bool
        public var accepted: Bool
    }

    public let store: MatchStore
    public var rules: Rules

    public init(store: MatchStore, rules: Rules = .init()) {
        self.store = store
        self.rules = rules
    }

    /// Matches `attachments` (only image/video on disk are looked at) against `assets`.
    public func run(attachments: [AttachmentRecord], assets: [AssetRecord],
                    progress: @escaping @Sendable (Progress) -> Void = { _ in },
                    comparisons: (@Sendable (Comparison) -> Void)? = nil) async throws -> [Match] {
        let lib = PhotosMatch.Library(assets)
        var keys: [String: (key: String, isVideo: Bool)] = [:]
        for a in assets { keys[a.localIdentifier] = (Self.key(a), a.mediaKind == .video) }
        let media = attachments.filter { ($0.kind == .image || $0.kind == .video) && $0.isOnDisk && $0.path != nil }
        let cachedAttachments = try store.attachments()
        let fines = try store.fineCorrelations()
        let assetSigs = AssetSignatures(store: store, cached: try store.assets(), side: rules.renderSide)
        let rules = self.rules, store = self.store
        let counter = Counter()

        return try await withThrowingTaskGroup(of: Match?.self) { group in
            var results: [Match] = []
            var next = 0
            func add() {
                guard next < media.count else { return }
                let a = media[next]; next += 1
                let cached = cachedAttachments[a.guid]
                group.addTask {
                    try Task.checkCancellation()
                    return await Self.match(a, cached: cached, lib: lib, keys: keys, assetSigs: assetSigs,
                                            store: store, rules: rules, fines: fines, comparisons: comparisons)
                }
            }
            for _ in 0..<rules.concurrency { add() }
            while let m = try await group.next() {
                if let m { results.append(m) }
                let done = counter.increment()
                if done % 50 == 0 || done == media.count {
                    progress(Progress(done: done, total: media.count, matched: results.count))
                }
                add()
            }
            return results
        }
    }

    static func match(_ a: AttachmentRecord, cached: (key: String, entry: MatchStore.AttachmentEntry)?,
                      lib: PhotosMatch.Library, keys: [String: (key: String, isVideo: Bool)],
                      assetSigs: AssetSignatures, store: MatchStore, rules: Rules, fines: [String: Double] = [:],
                      comparisons: (@Sendable (Comparison) -> Void)?, onFine: (@Sendable (Double) -> Void)? = nil) async -> Match? {
        let path = a.path!
        let key = "\(path)|\(a.fileBytes ?? -1)"
        var entry = cached?.key == key ? cached!.entry : MatchStore.AttachmentEntry()
        var dirty = cached?.key != key
        if entry.facts == nil {
            entry.facts = await AttachmentFacts.read(path: path, kind: a.kind, messageDate: a.date)
            dirty = true
        }
        defer { if dirty { try? store.save(attachment: a.guid, key: key, entry) } }
        guard let facts = entry.facts else { return nil }
        let cands = PhotosMatch.candidates(for: facts, in: lib, rules: rules.candidates)
        guard !cands.isEmpty else { return nil }
        if entry.signature == nil,
           let img = try? await FeaturePrints.image(ofFile: path, isVideo: facts.kind == .video, side: rules.renderSide) {
            entry.signature = PixelSignature(img)
            dirty = true
        }
        var best: Match?
        for c in cands {
            guard let k = keys[c.assetID] else { continue }
            let other = await assetSigs.get(c.assetID, key: k.key, isVideo: k.isVideo)
            let (method, corr, hash, usedFrame) = decide(facts, c, entry.signature, other, rules)
            comparisons?(Comparison(kind: facts.kind, evidence: c.evidence, correlation: corr, hash: hash,
                                    usedVideoFrame: usedFrame, accepted: method != nil))
            guard let method else { continue }
            let m = Match(attachmentRowID: a.rowID, assetID: c.assetID, method: method, correlation: corr)
            if best == nil || (m.correlation ?? 0) > (best!.correlation ?? 0) { best = m }
        }
        // Not the same file: look closer before calling it the same picture.
        if var b = best, b.method == .samePicture {
            let pair = "\(key)|\(b.assetID)|\(keys[b.assetID]?.key ?? "")"
            if let v = fines[pair] { b.fineCorrelation = v } else {
                guard let x = try? await FeaturePrints.image(ofFile: path, isVideo: false, side: rules.renderSide),
                      let y = try? await FeaturePrints.image(ofAsset: b.assetID, side: rules.renderSide) else { return nil }
                b.fineCorrelation = PixelSignature.fineCorrelation(x, y)
                try? store.save(fine: pair, b.fineCorrelation!)
            }
            onFine?(b.fineCorrelation!)
            guard b.fineCorrelation! >= rules.fineCorrelation else { return nil }
            best = b
        }
        return best
    }

    /// The decision for one candidate pair: method if they are the same item, plus diagnostics.
    static func decide(_ f: AttachmentFacts, _ c: PhotosMatch.Candidate, _ mine: PixelSignature?,
                       _ theirs: MatchStore.AssetEntry, _ rules: Rules) -> (Method?, Double?, Int?, Bool) {
        switch f.kind {
        case .image:
            guard let mine, let other = theirs.signature else { return (nil, nil, nil, false) }
            let corr = mine.correlation(other), hash = mine.hashDistance(other)
            if c.evidence == .identicalFile, corr >= rules.identicalFileCorrelation { return (.identicalFile, corr, hash, false) }
            guard corr >= rules.imageCorrelation, hash <= rules.imageHash else { return (nil, corr, hash, false) }
            return (.samePicture, corr, hash, false)
        case .video:
            if let mine, let frame = theirs.frameSignature {
                let corr = mine.correlation(frame), hash = mine.hashDistance(frame)
                guard corr >= rules.videoCorrelation, hash <= rules.videoHash else { return (nil, corr, hash, true) }
                return (c.evidence == .identicalFile ? .identicalFile : .sameVideoFrame, corr, hash, true)
            }
            // Original not on this Mac: metadata only, and only on strong evidence.
            if c.evidence == .identicalFile { return (.identicalFile, nil, nil, false) }
            if c.evidence == .sameCaptureTime, f.captureDateHasZone { return (.sameVideoMetadata, nil, nil, false) }
            return (nil, nil, nil, false)
        }
    }

    /// What a cached Photos render was made from; any change means re-render.
    static func key(_ a: AssetRecord) -> String {
        let primary: ResourceRecord.Kind = a.mediaKind == .video ? .video : .photo
        return "\(a.creationDate?.timeIntervalSinceReferenceDate ?? 0)|\(a.pixelWidth)x\(a.pixelHeight)|\(a.hasAdjustments)|\(a.resources.first { $0.kind == primary }?.bytes ?? 0)"
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock(); private var n = 0
        func increment() -> Int { lock.lock(); defer { lock.unlock() }; n += 1; return n }
    }
}

/// Photos-side signatures, rendered once per item (even when several attachments ask at once).
actor AssetSignatures {
    let store: MatchStore
    var cached: [String: (key: String, entry: MatchStore.AssetEntry)]
    var inFlight: [String: Task<MatchStore.AssetEntry, Never>] = [:]
    let side: CGFloat

    init(store: MatchStore, cached: [String: (key: String, entry: MatchStore.AssetEntry)], side: CGFloat) {
        self.store = store; self.cached = cached; self.side = side
    }

    func get(_ id: String, key: String, isVideo: Bool) async -> MatchStore.AssetEntry {
        if let c = cached[id], c.key == key { return c.entry }
        if let t = inFlight[id] { return await t.value }
        let side = self.side
        let t = Task { () -> MatchStore.AssetEntry in
            var e = MatchStore.AssetEntry()
            if let img = try? await FeaturePrints.image(ofAsset: id, side: side) { e.signature = PixelSignature(img) }
            if isVideo, let frame = await FeaturePrints.localFirstFrame(ofAsset: id, side: side) { e.frameSignature = PixelSignature(frame) }
            return e
        }
        inFlight[id] = t
        let e = await t.value
        inFlight[id] = nil
        cached[id] = (key, e)
        try? store.save(asset: id, key: key, e)
        return e
    }
}
