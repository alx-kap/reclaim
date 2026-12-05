import Foundation
import UniformTypeIdentifiers

/// Conservative per-lever savings estimates from scan results. Pure logic; formulas are
/// returned with each lever so the UI can show them. Levers can overlap (a JPEG burst frame
/// counts in two), so the UI must not add them up.
public struct SavingsEstimator: Sendable {
    public struct Settings: Sendable {
        public var preset: ReencodeProfile.Preset = .balanced
        /// Videos smaller than this aren't worth re-encoding (PLAN.md → M3 skip list).
        public var minimumVideoBytes: Int64 = 20_000_000
        /// Output must be ≤ this fraction of the input, else the encoder refuses (ARCHITECTURE.md).
        public var maximumOutputRatio: Double = 0.9
        /// Above this, the video is probably ProRes or Log, which v1 skips.
        public var proResBitrate: Double = 200_000_000
        public var rawSaving = 0.85
        public var jpegSaving = 0.45
        public var largeMessagesVideoBytes: Int64 = 10_000_000
        public var keepMessagesDays = 365
        public init() {}
    }

    public var settings: Settings
    public init(settings: Settings = Settings()) { self.settings = settings }

    /// All levers, largest estimate first; levers that delete texts come last.
    public func levers(assets: [AssetRecord], attachments: [AttachmentRecord], now: Date = Date()) -> [Lever] {
        let own = assets.filter { $0.source == .userLibrary }
        return [
            reencodeVideos(own), livePhotoVideos(own), burstFrames(own), rawToHEIC(own), jpegToHEIC(own),
            screenshots(own), messagesVideos(attachments), messagesOldAttachments(attachments, now: now),
        ].sorted { ($0.deletesTexts ? 1 : 0, $1.estimatedBytes) < ($1.deletesTexts ? 1 : 0, $0.estimatedBytes) }
    }

    // MARK: Photos levers

    public func reencodeVideos(_ assets: [AssetRecord]) -> Lever {
        var lever = Lever(id: .reencodeVideos, kind: .nonDestructive, title: "Re-encode large videos", milestone: "M3",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "Per 4K/1080p video: current size × (1 − measured mean ratio for its resolution at \(settings.preset.title), e.g. 4K \(Int(((settings.preset.expectedRatio(.uhd4K) ?? 0) * 100).rounded()))%). Videos that wouldn't get below \(Int(settings.maximumOutputRatio * 100))% are skipped when encoding.",
                          excluded: [:])
        for a in assets where a.mediaKind == .video {
            let videoResources = a.resources.filter { $0.kind == .video }
            let original = videoResources.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) }
            let reason: String? =
                a.subtypes.contains(.highFrameRate) ? "slo-mo" :
                a.subtypes.contains(.cinematic) ? "Cinematic" :
                a.subtypes.contains(.spatial) ? "spatial" :
                a.hasAdjustments ? "edited" :
                (videoResources.isEmpty || videoResources.contains { $0.bytes == nil }) ? "size unknown" :
                a.duration <= 0 ? "no duration" :
                !ReencodeProfile.Resolution(width: a.pixelWidth, height: a.pixelHeight).isSupported ? "720p or lower" :
                original < settings.minimumVideoBytes ? "under \(settings.minimumVideoBytes / 1_000_000) MB" :
                Double(original) * 8 / a.duration > settings.proResBitrate ? "likely ProRes/Log" : nil
            if let reason { lever.excluded[reason, default: .init()].add(a.knownBytes); continue }

            let resolution = ReencodeProfile.Resolution(width: a.pixelWidth, height: a.pixelHeight)
            let ratio = settings.preset.expectedRatio(resolution) ?? 1
            let output = Int64((Double(original) * ratio).rounded(.up))
            lever.candidateCount += 1
            lever.candidateBytes += original
            lever.estimatedBytes += original - output
        }
        return lever
    }

    public func livePhotoVideos(_ assets: [AssetRecord]) -> Lever {
        var lever = Lever(id: .livePhotoVideos, kind: .nonDestructive, title: "Turn Live Photos into stills", milestone: "M6",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "Sum of the Live Photo video part of non-favorite, unedited Live Photos.",
                          excluded: [:])
        for a in assets where a.mediaKind == .image && a.subtypes.contains(.live) {
            let paired = a.resources.filter { $0.kind == .pairedVideo }
            if a.isFavorite { lever.excluded["favorite", default: .init()].add(a.bytes(of: .pairedVideo)); continue }
            if a.hasAdjustments { lever.excluded["edited", default: .init()].add(a.bytes(of: .pairedVideo)); continue }
            if paired.isEmpty || paired.contains(where: { $0.bytes == nil }) {
                lever.excluded["size unknown", default: .init()].add(0); continue
            }
            let b = a.bytes(of: .pairedVideo)
            lever.candidateCount += 1
            lever.candidateBytes += b
            lever.estimatedBytes += b
        }
        return lever
    }

    public func burstFrames(_ assets: [AssetRecord]) -> Lever {
        var lever = Lever(id: .burstFrames, kind: .deletionCandidates, title: "Delete unpicked burst frames", milestone: "M4",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "Sum of burst frames that are neither picked nor the burst's cover; favorites, hidden, edited and album items left out.",
                          excluded: [:])
        for a in assets where a.burstIdentifier != nil && a.burstSelection.isEmpty && !a.representsBurst {
            if a.isProtectedFromAutoSelection { lever.excluded["favorite, hidden, edited or in an album", default: .init()].add(a.knownBytes); continue }
            lever.candidateCount += 1
            lever.candidateBytes += a.knownBytes
            lever.estimatedBytes += a.knownBytes
        }
        return lever
    }

    public func rawToHEIC(_ assets: [AssetRecord]) -> Lever {
        var lever = Lever(id: .rawToHEIC, kind: .nonDestructive, title: "Convert RAW to HEIC", milestone: "M6",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "RAW bytes × \(settings.rawSaving) (unedited photos).", excluded: [:])
        for a in assets where a.mediaKind == .image {
            let raw = a.resources.filter { ($0.kind == .photo || $0.kind == .alternatePhoto) && Self.isRAW($0.uti) }
            guard !raw.isEmpty else { continue }
            let b = raw.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) }
            if a.hasAdjustments { lever.excluded["edited", default: .init()].add(b); continue }
            lever.candidateCount += 1
            lever.candidateBytes += b
            lever.estimatedBytes += Int64(Double(b) * settings.rawSaving)
        }
        return lever
    }

    public func jpegToHEIC(_ assets: [AssetRecord]) -> Lever {
        var lever = Lever(id: .jpegToHEIC, kind: .nonDestructive, title: "Convert JPEG photos to HEIC", milestone: "M6",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "JPEG original bytes × \(settings.jpegSaving) (unedited photos; to validate on a sample in M6).",
                          excluded: [:])
        for a in assets where a.mediaKind == .image {
            let jpeg = a.resources.filter { $0.kind == .photo && Self.isJPEG($0.uti) }
            guard !jpeg.isEmpty else { continue }
            let b = jpeg.reduce(Int64(0)) { $0 + ($1.bytes ?? 0) }
            if a.hasAdjustments { lever.excluded["edited", default: .init()].add(b); continue }
            lever.candidateCount += 1
            lever.candidateBytes += b
            lever.estimatedBytes += Int64(Double(b) * settings.jpegSaving)
        }
        return lever
    }

    public func screenshots(_ assets: [AssetRecord]) -> Lever {
        var lever = Lever(id: .screenshots, kind: .deletionCandidates, title: "Review screenshots", milestone: "M5",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "Sum of screenshots; favorites, hidden, edited and album items left out.", excluded: [:])
        for a in assets where a.subtypes.contains(.screenshot) {
            if a.isProtectedFromAutoSelection { lever.excluded["favorite, hidden, edited or in an album", default: .init()].add(a.knownBytes); continue }
            lever.candidateCount += 1
            lever.candidateBytes += a.knownBytes
            lever.estimatedBytes += a.knownBytes
        }
        return lever
    }

    // MARK: Messages levers (deletion happens in Messages, never by us)

    public func messagesVideos(_ attachments: [AttachmentRecord]) -> Lever {
        var lever = Lever(id: .messagesVideos, kind: .deletionCandidates, title: "Delete large videos in Messages", milestone: "M2",
                          estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "Sum of video attachments of \(settings.largeMessagesVideoBytes / 1_000_000) MB or more. Deleted in Messages, not by Reclaim.",
                          excluded: [:])
        for a in attachments where a.kind == .video && a.bytes >= settings.largeMessagesVideoBytes {
            lever.candidateCount += 1
            lever.candidateBytes += a.bytes
            lever.estimatedBytes += a.bytes
        }
        return lever
    }

    public func messagesOldAttachments(_ attachments: [AttachmentRecord], now: Date) -> Lever {
        let cutoff = now.addingTimeInterval(-Double(settings.keepMessagesDays) * 86_400)
        var lever = Lever(id: .messagesOldAttachments, kind: .deletionCandidates,
                          title: "Keep Messages for \(settings.keepMessagesDays == 365 ? "1 year" : "\(settings.keepMessagesDays) days")",
                          milestone: "M2", estimatedBytes: 0, candidateBytes: 0, candidateCount: 0,
                          formula: "Sum of attachments older than \(settings.keepMessagesDays) days. Messages' own setting also deletes the texts.",
                          excluded: [:])
        for a in attachments {
            guard let d = a.date else { lever.excluded["no date", default: .init()].add(a.bytes); continue }
            guard d < cutoff else { continue }
            lever.candidateCount += 1
            lever.candidateBytes += a.bytes
            lever.estimatedBytes += a.bytes
        }
        return lever
    }

    // MARK: Helpers

    static func isRAW(_ uti: String) -> Bool {
        guard let t = UTType(uti) else { return false }
        return t.conforms(to: .rawImage)
    }

    static func isJPEG(_ uti: String) -> Bool {
        guard let t = UTType(uti) else { return false }
        return t.conforms(to: .jpeg)
    }
}
