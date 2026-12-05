import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// M4 research spike (read-only): how much space sits in runs of similar photos and in
/// duplicate videos. Photos: runs of shots ≤ 10 s apart with the same shape, split where the
/// picture changes (Vision feature print distance, plus the 32 px pixel signature). Videos:
/// same length (0.1 s) and shape, compared by poster frame. Writes aggregates to the report
/// and contact sheets of sample groups to ~/Library/Caches/Reclaim/spikes/best-shot/ (private,
/// never in the repo). Launch: `--spike --best-shot-survey [--count N]` (N = photo runs).
public enum BestShotSurvey {
    struct Item: Sendable {
        let asset: AssetRecord
        var image: CGImage?
        var print: FeaturePrints.Print?
        var sig: PixelSignature?
    }

    public static func run(into r: SpikeReport, runLimit: Int?, progress: @escaping @Sendable (String) -> Void) async {
        r.section("Best shot survey")
        let photos: [AssetRecord]
        do { photos = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets }
        catch { r.add("Index: \(error)"); return }
        let lib = photos.filter { $0.source == .userLibrary && $0.creationDate != nil }
        let sheets = ReclaimPaths.caches.appendingPathComponent("spikes/best-shot", isDirectory: true)
        try? FileManager.default.removeItem(at: sheets)
        try? FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
        let start = ContinuousClock.now

        // MARK: Photos
        let imgs = lib.filter { $0.mediaKind == .image && !$0.subtypes.contains(.screenshot) }
            .sorted { $0.creationDate! < $1.creationDate! }
        var runs: [[AssetRecord]] = []
        var cur: [AssetRecord] = []
        for a in imgs {
            if let last = cur.last, a.creationDate!.timeIntervalSince(last.creationDate!) <= 10, sameShape(a, last) {
                cur.append(a)
            } else {
                if cur.count > 1 { runs.append(cur) }
                cur = [a]
            }
        }
        if cur.count > 1 { runs.append(cur) }
        if let runLimit, runLimit < runs.count {
            var rng = SeededRandom(seed: 42)
            runs = Array(runs.shuffled(using: &rng).prefix(runLimit)).sorted { $0[0].creationDate! < $1[0].creationDate! }
        }
        let photoCount = runs.reduce(0) { $0 + $1.count }
        r.add("Photo runs (≤ 10 s, same shape): \(runs.count) runs, \(photoCount) photos\(runLimit != nil ? " (sample)" : "")")
        let analyzed = await analyze(runs.flatMap { $0 }, label: "photos", progress: progress)
        let byID = Dictionary(uniqueKeysWithValues: analyzed.map { ($0.asset.localIdentifier, $0) })
        let photoRuns = runs.map { $0.map { byID[$0.localIdentifier]! } }
        let failed = analyzed.filter { $0.print == nil }.count
        r.add("Thumbnails/prints failed: \(failed)")

        // Distances between neighbours in a run.
        var dists: [Double] = [], corrs: [Double] = []
        for run in photoRuns {
            for (a, b) in zip(run, run.dropFirst()) {
                if let pa = a.print, let pb = b.print, let d = pa.distance(to: pb) { dists.append(d) }
                if let sa = a.sig, let sb = b.sig { corrs.append(sa.correlation(sb)) }
            }
        }
        r.add("Neighbour feature-print distance: " + quantiles(dists))
        r.add("Neighbour pixel correlation (32 px): " + quantiles(corrs))
        r.add("")
        r.add("Keep one per group (largest kept); groups split where neighbour distance > T:")
        for t in [0.3, 0.4, 0.5, 0.6, 0.7, 0.8] {
            let groups = photoRuns.flatMap { split($0, threshold: t) }.filter { $0.count > 1 }
            let extra = groups.reduce(Int64(0)) { $0 + allButLargest($1.map(\.asset)) }
            let unprot = groups.reduce(Int64(0)) { acc, g in
                let free = g.map(\.asset).filter { !$0.isProtectedFromAutoSelection }
                let keep = free.count == g.count ? (free.map(\.knownBytes).max() ?? 0) : 0
                return acc + free.reduce(0) { $0 + $1.knownBytes } - keep
            }
            let sizes = Dictionary(grouping: groups, by: { min($0.count, 6) }).mapValues(\.count).sorted { $0.key < $1.key }
            r.add("  T = \(t): \(groups.count) groups, \(groups.reduce(0) { $0 + $1.count }) photos, all but one \(SpikeReport.gb(extra)) (not protected \(SpikeReport.gb(unprot))); sizes \(sizes.map { "\($0.key == 6 ? "6+" : "\($0.key)"):\($0.value)" }.joined(separator: " "))")
        }
        // Contact sheets: 30 runs spread over the list, each labelled with its distances.
        let step = max(1, photoRuns.count / 30)
        for (n, run) in photoRuns.enumerated() where n % step == 0 && n / step < 30 {
            let labels = [""] + zip(run, run.dropFirst()).map { a, b in
                let d = (a.print.flatMap { pa in b.print.flatMap { pa.distance(to: $0) } }).map { String(format: "d %.2f", $0) } ?? "d ?"
                let c = (a.sig.flatMap { sa in b.sig.map { sa.correlation($0) } }).map { String(format: "c %.3f", $0) } ?? ""
                return "\(d) \(c)"
            }
            writeSheet(run.prefix(8).map(\.image), labels: Array(labels.prefix(8)), to: sheets.appendingPathComponent(String(format: "photos-%02d.png", n / step)))
        }

        // MARK: Videos
        r.section("Duplicate videos")
        let vids = lib.filter { $0.mediaKind == .video && $0.duration >= 3 }
        let candidates = Dictionary(grouping: vids, by: { VideoKey(duration: Int(($0.duration * 10).rounded()), long: max($0.pixelWidth, $0.pixelHeight), short: min($0.pixelWidth, $0.pixelHeight)) })
            .values.filter { $0.count > 1 }
        r.add("Same length (0.1 s) and shape: \(candidates.count) groups, \(candidates.reduce(0) { $0 + $1.count }) videos")
        let vAnalyzed = await analyze(candidates.flatMap { $0 }, label: "videos", progress: progress, prints: false)
        let vByID = Dictionary(uniqueKeysWithValues: vAnalyzed.map { ($0.asset.localIdentifier, $0) })
        var pairCorrs: [Double] = []
        var dupGroups: [[Item]] = []
        for g in candidates {
            let items = g.map { vByID[$0.localIdentifier]! }
            // Union-find over pairs whose poster frames are the same picture.
            var parent = Array(items.indices)
            func root(_ i: Int) -> Int { var i = i; while parent[i] != i { i = parent[i] }; return i }
            for i in items.indices { for j in items.indices where j > i {
                guard let a = items[i].sig, let b = items[j].sig else { continue }
                let c = a.correlation(b)
                pairCorrs.append(c)
                if c >= 0.98 && a.hashDistance(b) <= 8 { parent[root(j)] = root(i) }
            } }
            for members in Dictionary(grouping: items.indices, by: root).values where members.count > 1 {
                dupGroups.append(members.map { items[$0] })
            }
        }
        r.add("Pair poster-frame correlation: " + quantiles(pairCorrs))
        let pairBuckets = [(0.99, 1.01), (0.98, 0.99), (0.95, 0.98), (0.9, 0.95), (-1.0, 0.9)].map { lo, hi in "[\(lo), \(hi)): \(pairCorrs.filter { $0 >= lo && $0 < hi }.count)" }
        r.add("  buckets " + pairBuckets.joined(separator: " · "))
        let vExtra = dupGroups.reduce(Int64(0)) { $0 + allButLargest($1.map(\.asset)) }
        r.add("Same poster frame (corr ≥ 0.98, dHash ≤ 8): \(dupGroups.count) groups, \(dupGroups.reduce(0) { $0 + $1.count }) videos, all but one \(SpikeReport.gb(vExtra))")
        for (n, g) in dupGroups.sorted(by: { allButLargest($0.map(\.asset)) > allButLargest($1.map(\.asset)) }).prefix(25).enumerated() {
            let desc = g.map { i in
                "\(i.asset.creationDate!.formatted(.iso8601.year().month().day())) \(SpikeReport.gb(i.asset.knownBytes))\(i.asset.hasAdjustments ? " edited" : "")\(i.asset.isFavorite ? " fav" : "")\(i.asset.userAlbumCount > 0 ? " album" : "")"
            }
            r.add(String(format: "  %02d ", n) + "\(String(format: "%.1f", g[0].asset.duration)) s · " + desc.joined(separator: " | "))
            writeSheet(g.prefix(6).map(\.image), labels: desc, to: sheets.appendingPathComponent(String(format: "videos-%02d.png", n)))
        }
        // Near misses, to check the threshold.
        var near: [(Double, Item, Item)] = []
        for g in candidates {
            let items = g.map { vByID[$0.localIdentifier]! }
            for i in items.indices { for j in items.indices where j > i {
                if let a = items[i].sig, let b = items[j].sig { let c = a.correlation(b); if c >= 0.85 && c < 0.98 { near.append((c, items[i], items[j])) } }
            } }
        }
        r.add("Near misses (0.85 ≤ corr < 0.98): \(near.count)")
        for (n, x) in near.sorted(by: { $0.0 > $1.0 }).prefix(10).enumerated() {
            writeSheet([x.1.image, x.2.image], labels: [String(format: "c %.3f", x.0), ""], to: sheets.appendingPathComponent(String(format: "videos-near-%02d.png", n)))
        }
        r.add("")
        r.add("Time: \(SpikeReport.secs(ContinuousClock.now - start)) · contact sheets in \(sheets.path)")
    }

    struct VideoKey: Hashable { let duration: Int, long: Int, short: Int }

    static func sameShape(_ a: AssetRecord, _ b: AssetRecord) -> Bool {
        a.pixelWidth * b.pixelHeight == a.pixelHeight * b.pixelWidth || a.pixelWidth * b.pixelWidth == a.pixelHeight * b.pixelHeight
    }

    static func allButLargest(_ xs: [AssetRecord]) -> Int64 {
        xs.reduce(0) { $0 + $1.knownBytes } - (xs.map(\.knownBytes).max() ?? 0)
    }

    static func split(_ run: [Item], threshold: Double) -> [[Item]] {
        var out: [[Item]] = [], cur: [Item] = []
        for item in run {
            if let last = cur.last {
                let d = last.print.flatMap { a in item.print.flatMap { a.distance(to: $0) } } ?? .infinity
                if d > threshold { out.append(cur); cur = [] }
            }
            cur.append(item)
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    static func analyze(_ assets: [AssetRecord], label: String, progress: @escaping @Sendable (String) -> Void, prints: Bool = true) async -> [Item] {
        let total = assets.count
        return await withTaskGroup(of: Item.self) { group in
            var out: [Item] = []
            var next = 0
            func add() {
                let a = assets[next]; next += 1
                group.addTask {
                    let img = try? await FeaturePrints.image(ofAsset: a.localIdentifier, side: 256)
                    let p = prints ? img.flatMap { try? FeaturePrints.print($0) } : nil
                    return Item(asset: a, image: img, print: p, sig: img.flatMap { PixelSignature($0) })
                }
            }
            for _ in 0..<min(8, total) { add() }
            while let item = await group.next() {
                out.append(item)
                if out.count % 200 == 0 { progress("\(label): \(out.count) of \(total)") }
                if next < total { add() }
            }
            return out
        }
    }

    static func quantiles(_ xs: [Double]) -> String {
        guard !xs.isEmpty else { return "none" }
        let s = xs.sorted()
        func q(_ p: Double) -> String { String(format: "%.3f", s[min(s.count - 1, Int(Double(s.count) * p))]) }
        return "n \(s.count) · p10 \(q(0.1)) · p25 \(q(0.25)) · median \(q(0.5)) · p75 \(q(0.75)) · p90 \(q(0.9))"
    }

    /// A strip of thumbnails with a caption line per tile (private image, for eyeballing).
    static func writeSheet(_ images: [CGImage?], labels: [String], to url: URL) {
        let tile = 256, pad = 8, captionH = 34
        let w = images.count * (tile + pad) + pad, h = tile + captionH + pad * 2
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: w, height: h).fill()
        for (i, img) in images.enumerated() {
            let x = pad + i * (tile + pad)
            if let img {
                let s = CGFloat(tile) / CGFloat(max(img.width, img.height))
                let iw = CGFloat(img.width) * s, ih = CGFloat(img.height) * s
                NSGraphicsContext.current!.cgContext.draw(img, in: CGRect(x: CGFloat(x) + (CGFloat(tile) - iw) / 2, y: CGFloat(captionH + pad) + (CGFloat(tile) - ih) / 2, width: iw, height: ih))
            }
            if i < labels.count {
                (labels[i] as NSString).draw(in: NSRect(x: x, y: 2, width: tile, height: captionH),
                                             withAttributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.black])
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
