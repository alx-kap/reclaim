import Foundation

/// "Already in Photos" (M2 task 2): finds, for a Messages attachment, the Photos items that
/// could be the same picture or video. Pure logic over plain records so it can be unit-tested;
/// reading files (`AttachmentFacts.read`) and comparing pixels (`FeaturePrints`) live elsewhere.
/// Read-only for both Messages and Photos.

/// What we know about an attachment file on disk.
public struct AttachmentFacts: Sendable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable { case image, video }

    public var kind: Kind
    /// Capture date from the file's own metadata (EXIF / QuickTime), nil when absent.
    public var captureDate: Date?
    /// True when the capture date carried a time zone (EXIF OffsetTimeOriginal, QuickTime ISO date).
    /// Without one it was read as local time and may be off by a whole number of hours.
    public var captureDateHasZone: Bool
    /// When the message was sent or received.
    public var messageDate: Date?
    /// Display (oriented) pixel size.
    public var width: Int
    public var height: Int
    public var duration: Double
    /// Size of the file itself (no Live Photo video).
    public var fileBytes: Int64

    public init(kind: Kind, captureDate: Date?, captureDateHasZone: Bool, messageDate: Date?,
                width: Int, height: Int, duration: Double = 0, fileBytes: Int64) {
        self.kind = kind; self.captureDate = captureDate; self.captureDateHasZone = captureDateHasZone
        self.messageDate = messageDate; self.width = width; self.height = height
        self.duration = duration; self.fileBytes = fileBytes
    }

    public var aspect: Double? { width > 0 && height > 0 ? Double(width) / Double(height) : nil }
}

public enum PhotosMatch {
    /// How a candidate was found. Ordered from strongest to weakest evidence.
    public enum Evidence: Int, Sendable, Codable, Comparable {
        /// Same file size as the Photos original (Messages → Save copies the file).
        case identicalFile = 0
        /// Capture dates agree to the second (allowing a whole-hour zone shift when unzoned).
        case sameCaptureTime = 1
        /// Only near in time to the message; needs a pixel comparison to mean anything.
        case nearMessageDate = 2

        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Candidate: Sendable, Hashable {
        public var assetID: String
        public var evidence: Evidence
        /// Seconds between the attachment's date and the asset's (after any zone correction).
        public var timeDelta: Double
    }

    public struct Rules: Sendable {
        public var captureTolerance: Double = 2           // seconds
        public var messageWindow: Double = 3 * 86_400      // ± around the message date
        public var aspectTolerance: Double = 0.02          // relative
        public var durationTolerance: Double = 0.6         // seconds, or 2% when longer
        public var maxPerAttachment = 12
        public init() {}
    }

    /// The Photos side, indexed for lookups by date and by original file size.
    public struct Library: Sendable {
        struct Entry: Sendable {
            var id: String
            var kind: AttachmentFacts.Kind
            var date: Double
            var aspect: Double?
            var duration: Double
            var originalBytes: Int64?
        }
        let byDate: [Entry]                         // sorted by date
        let bySize: [Int64: [Int]]                  // original bytes → indices into byDate

        public init(_ assets: [AssetRecord]) {
            var entries: [Entry] = []
            for a in assets where a.source == .userLibrary {
                let kind: AttachmentFacts.Kind
                switch a.mediaKind {
                case .image: kind = .image
                case .video: kind = .video
                default: continue
                }
                guard let d = a.creationDate else { continue }
                let primary: ResourceRecord.Kind = kind == .video ? .video : .photo
                entries.append(Entry(
                    id: a.localIdentifier, kind: kind, date: d.timeIntervalSinceReferenceDate,
                    aspect: a.pixelWidth > 0 && a.pixelHeight > 0 ? Double(a.pixelWidth) / Double(a.pixelHeight) : nil,
                    duration: a.duration,
                    originalBytes: a.resources.first { $0.kind == primary }?.bytes))
            }
            entries.sort { $0.date < $1.date }
            var sizes: [Int64: [Int]] = [:]
            for (i, e) in entries.enumerated() { if let b = e.originalBytes { sizes[b, default: []].append(i) } }
            byDate = entries
            bySize = sizes
        }

        public var count: Int { byDate.count }

        /// Indices of entries with date in [from, to].
        func range(_ from: Double, _ to: Double) -> Range<Int> {
            func lower(_ t: Double) -> Int {
                var lo = 0, hi = byDate.count
                while lo < hi { let m = (lo + hi) / 2; if byDate[m].date < t { lo = m + 1 } else { hi = m } }
                return lo
            }
            return lower(from)..<lower(nextUp(to))
        }

        private func nextUp(_ t: Double) -> Double { t.nextUp }
    }

    /// Candidates for one attachment, strongest first. Shape (aspect, duration) must agree for
    /// every tier; an identical file size is accepted anywhere in the library.
    public static func candidates(for f: AttachmentFacts, in lib: Library, rules: Rules = .init()) -> [Candidate] {
        var found: [String: Candidate] = [:]
        func consider(_ e: Library.Entry, _ ev: Evidence, _ delta: Double) {
            guard e.kind == f.kind, shapeMatches(f, e, rules) else { return }
            let c = Candidate(assetID: e.id, evidence: ev, timeDelta: delta)
            if let old = found[e.id], (old.evidence, abs(old.timeDelta)) <= (ev, abs(delta)) { return }
            found[e.id] = c
        }
        let anchor = (f.captureDate ?? f.messageDate)?.timeIntervalSinceReferenceDate
        if f.fileBytes > 0, let hits = lib.bySize[f.fileBytes] {
            for i in hits { let e = lib.byDate[i]; consider(e, .identicalFile, anchor.map { e.date - $0 } ?? 0) }
        }
        if let cap = f.captureDate?.timeIntervalSinceReferenceDate {
            let spread = f.captureDateHasZone ? rules.captureTolerance : 14 * 3600 + rules.captureTolerance
            for i in lib.range(cap - spread, cap + spread) {
                let e = lib.byDate[i]
                if let delta = captureDelta(e.date - cap, zoned: f.captureDateHasZone, tolerance: rules.captureTolerance) {
                    consider(e, .sameCaptureTime, delta)
                }
            }
        }
        if let msg = f.messageDate?.timeIntervalSinceReferenceDate {
            for i in lib.range(msg - rules.messageWindow, msg + rules.messageWindow) {
                let e = lib.byDate[i]
                consider(e, .nearMessageDate, e.date - msg)
            }
        }
        return found.values
            .sorted { ($0.evidence, abs($0.timeDelta)) < ($1.evidence, abs($1.timeDelta)) }
            .prefix(rules.maxPerAttachment).map { $0 }
    }

    /// The remaining difference when two capture times agree, else nil. Unzoned dates may be
    /// off by a whole number of quarter hours (time zones), up to 14 h.
    static func captureDelta(_ diff: Double, zoned: Bool, tolerance: Double) -> Double? {
        if abs(diff) <= tolerance { return diff }
        guard !zoned, abs(diff) <= 14 * 3600 + tolerance else { return nil }
        let shift = (diff / 900).rounded() * 900
        let rest = diff - shift
        return abs(rest) <= tolerance ? rest : nil
    }

    static func shapeMatches(_ f: AttachmentFacts, _ e: Library.Entry, _ rules: Rules) -> Bool {
        if let a = f.aspect, let b = e.aspect {
            // Either orientation: some files store rotation the other way round.
            let same = abs(a - b) / b <= rules.aspectTolerance
            let turned = abs(a - 1 / b) * b <= rules.aspectTolerance
            if !same && !turned { return false }
        }
        if f.kind == .video {
            let tol = max(rules.durationTolerance, e.duration * 0.02)
            if abs(f.duration - e.duration) > tol { return false }
        }
        return true
    }
}
