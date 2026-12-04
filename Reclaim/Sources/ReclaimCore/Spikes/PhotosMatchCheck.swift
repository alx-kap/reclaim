import AppKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// M2 spike for "Already in Photos": runs `PhotosMatcher` on a sample (or all) of the image and
/// video attachments on this Mac and reports how much matched, by method, plus the pixel
/// correlation of every compared pair, so thresholds can be checked against data. The report
/// has aggregates only. A private contact sheet of borderline pairs goes to
/// ~/Library/Caches/Reclaim/spikes/match-sheet/ (never shared).
/// Launch: `--spike --match-photos [--count N | --all]`.
public enum PhotosMatchCheck {
    final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private(set) var items: [PhotosMatcher.Comparison] = []
        func add(_ c: PhotosMatcher.Comparison) { lock.lock(); items.append(c); lock.unlock() }
    }

    public static func run(into r: SpikeReport, count: Int?, status: @escaping @Sendable (String) -> Void) async {
        r.section("Already in Photos — PhotosMatcher (\(count.map { "sample \($0)" } ?? "all"))")
        let photos: [AssetRecord], atts: [AttachmentRecord]
        do {
            let indexer = AuditIndexer(store: try IndexStore())
            photos = try indexer.cachedPhotos().assets
            atts = try indexer.cachedMessages().attachments
        } catch { r.add("Index not readable: \(error)"); return }
        let media = atts.filter { ($0.kind == .image || $0.kind == .video) && $0.isOnDisk && $0.path != nil }
        var rng = SeededRandom(seed: 42)
        let sample = count.map { Array(media.shuffled(using: &rng).prefix($0)) } ?? media
        r.add("Photos items: \(photos.count); image/video attachments on this Mac: \(media.count) (\(SpikeReport.gb(media.reduce(0) { $0 + $1.bytes }))); looking at \(sample.count) (\(SpikeReport.gb(sample.reduce(0) { $0 + $1.bytes })))")

        let collector = Collector()
        let matches: [PhotosMatcher.Match]
        let clock = ContinuousClock(), start = clock.now
        do {
            let matcher = PhotosMatcher(store: try MatchStore())
            matches = try await matcher.run(attachments: sample, assets: photos, progress: { p in
                status("Matching \(p.done)/\(p.total) — \(p.matched) in Photos")
            }, comparisons: { collector.add($0) })
        } catch { r.add("Matcher failed: \(error)"); return }
        r.add("Time: \(SpikeReport.secs(clock.now - start)) (cache: \(MatchStore.defaultURL.path))")

        let byRow = Dictionary(uniqueKeysWithValues: sample.map { ($0.rowID, $0) })
        func bytes(_ ms: [PhotosMatcher.Match]) -> Int64 { ms.reduce(0) { $0 + (byRow[$1.attachmentRowID]?.bytes ?? 0) } }
        r.add("Already in Photos: \(matches.count) of \(sample.count) attachments, \(SpikeReport.gb(bytes(matches))) of \(SpikeReport.gb(sample.reduce(0) { $0 + $1.bytes }))")
        for m in PhotosMatcher.Method.allCases {
            let xs = matches.filter { $0.method == m }
            r.add("  \(m): \(xs.count), \(SpikeReport.gb(bytes(xs)))")
        }
        for kind in [AttachmentRecord.Kind.image, .video] {
            let all = sample.filter { $0.kind == kind }
            let hit = matches.filter { byRow[$0.attachmentRowID]?.kind == kind }
            r.add("  \(kind): \(hit.count) of \(all.count), \(SpikeReport.gb(bytes(hit))) of \(SpikeReport.gb(all.reduce(0) { $0 + $1.bytes }))")
        }

        let edges: [Double] = [0.5, 0.8, 0.9, 0.95, 0.97, 0.98, 0.99, 0.995, 0.998, 1.01]
        func hist(_ xs: [Double]) -> String {
            var lo = -1.0
            return edges.map { hi in let c = xs.filter { $0 >= lo && $0 < hi }.count; defer { lo = hi }; return "<\(hi):\(c)" }.joined(separator: " ")
        }
        let cs = collector.items
        for kind in [AttachmentFacts.Kind.image, .video] {
            for ev in [PhotosMatch.Evidence.identicalFile, .sameCaptureTime, .nearMessageDate] {
                let xs = cs.filter { $0.kind == kind && $0.evidence == ev }
                let corr = xs.compactMap(\.correlation)
                r.add("Pairs \(kind)/\(ev): \(xs.count) (pixel-compared \(corr.count), video frame \(xs.filter(\.usedVideoFrame).count)); correlation \(hist(corr))")
            }
        }
        status("Writing contact sheet…")
        await writeSheet(matches: matches, byRow: byRow)
        let fine = matches.compactMap(\.fineCorrelation)
        r.add("Same-picture fine (128 px) correlation (\(fine.count)): \(hist(fine))")
        r.add("Contact sheet (private): \(sheetDir.path)/index.html")
    }

    static var sheetDir: URL { ReclaimPaths.caches.appending(path: "spikes/match-sheet") }

    /// The accepted matches with the lowest correlation, and the metadata-only video matches,
    /// side by side for a spot check.
    static func writeSheet(matches: [PhotosMatcher.Match], byRow: [Int64: AttachmentRecord]) async {
        let fm = FileManager.default
        try? fm.removeItem(at: sheetDir)
        try? fm.createDirectory(at: sheetDir, withIntermediateDirectories: true)
        let weakest = matches.filter { $0.fineCorrelation != nil }.sorted { $0.fineCorrelation! < $1.fineCorrelation! }.prefix(24)
        let metadata = matches.filter { $0.correlation == nil }.prefix(12)
        var html = "<html><body style='font:12px -apple-system'><h2>Weakest accepted matches</h2><table>"
        var i = 0
        for (title, group) in [("pixel", Array(weakest)), ("metadata only", Array(metadata))] {
            html += "<tr><th colspan=3>\(title)</th></tr>"
            for m in group {
                guard let a = byRow[m.attachmentRowID], let path = a.path else { continue }
                i += 1
                guard let x = try? await FeaturePrints.image(ofFile: path, isVideo: a.kind == .video, side: 384),
                      let y = try? await FeaturePrints.image(ofAsset: m.assetID, side: 384) else { continue }
                save(x, "\(i)a.jpg"); save(y, "\(i)b.jpg")
                html += "<tr><td><img src='\(i)a.jpg' height=160></td><td><img src='\(i)b.jpg' height=160></td>"
                    + "<td>\(m.method.rawValue)<br>\(m.correlation.map { String(format: "%.4f", $0) } ?? "—")<br>fine \(m.fineCorrelation.map { String(format: "%.4f", $0) } ?? "—")</td></tr>"
            }
        }
        try? (html + "</table></body></html>").write(to: sheetDir.appending(path: "index.html"), atomically: true, encoding: .utf8)
    }

    static func save(_ image: CGImage, _ name: String) {
        guard let dest = CGImageDestinationCreateWithURL(sheetDir.appending(path: name) as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
        CGImageDestinationFinalize(dest)
    }
}

/// Deterministic shuffles for spikes.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E3779B97F4A7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
