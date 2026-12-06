import CoreGraphics
import Foundation

/// M5 step 1 check: runs `ClutterFinder` on the real library and reports what each category
/// holds, the measurement spread, and contact sheets for calibrating the blur rules (private
/// images in ~/Library/Caches/Reclaim/spikes/clutter-sheets). Read-only.
/// Launch: `--spike --clutter-survey`.
public enum ClutterSurvey {
    public static func run(into r: SpikeReport, progress: @escaping @Sendable (String) -> Void) async {
        r.section("Clutter survey")
        let assets: [AssetRecord]
        let finder: ClutterFinder
        do {
            assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets
            finder = ClutterFinder(store: try SimilarityStore())
        } catch { r.add("Setup: \(error)"); return }

        var result: ClutterFinder.Result?
        for pass in ["first", "cached"] {
            let start = ContinuousClock.now
            do {
                result = try await finder.run(assets: assets) { p in progress("\(pass): \(p.done) of \(p.total)") }
            } catch { r.add("\(pass) run: \(error)"); return }
            r.add("Run (\(pass)): \(SpikeReport.secs(ContinuousClock.now - start)), failed renders \(result!.failed)")
        }
        guard let result else { return }
        let analyzed = assets.filter(ClutterSorter.needsAnalysis)
        r.add("Eligible items \(assets.filter(ClutterSorter.isEligible).count) of \(assets.count); photos analyzed \(result.features.count) of \(analyzed.count)")
        r.add("")
        for c in ClutterCategory.allCases {
            let xs = result.categories[c] ?? []
            let edited = xs.filter(\.hasAdjustments).count, album = xs.filter { $0.userAlbumCount > 0 }.count
            r.add("\(c.title): \(xs.count) items, \(SpikeReport.gb(xs.reduce(0) { $0 + $1.knownBytes })) · edited \(edited) · in albums \(album)")
        }
        let f = Array(result.features.values)
        r.add("")
        r.add("Sharpness (sharpest tile): " + BestShotSurvey.quantiles(f.map(\.sharpness)))
        r.add("  p1/p2/p5: " + [0.01, 0.02, 0.05].map { p in String(format: "%.1f", f.map(\.sharpness).sorted()[Int(Double(f.count) * p)]) }.joined(separator: " / "))
        r.add("Aesthetics: " + BestShotSurvey.quantiles(f.compactMap(\.aesthetics)))
        r.add("Brightness: " + BestShotSurvey.quantiles(f.map(\.brightness)))
        r.add("Utility: \(f.filter(\.isUtility).count)")

        // Contact sheets: lowest sharpness, darkest, a sample of documents and of blurry picks.
        let sheets = ReclaimPaths.caches.appending(path: "spikes/clutter-sheets")
        try? FileManager.default.removeItem(at: sheets)
        try? FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
        let byID = Dictionary(analyzed.map { ($0.localIdentifier, $0) }, uniquingKeysWith: { a, _ in a })
        func label(_ id: String) -> String {
            guard let x = result.features[id] else { return "" }
            return String(format: "s %.0f a %.2f b %.2f%@", x.sharpness, x.aesthetics ?? 9, x.brightness, x.isUtility ? " U" : "")
        }
        func sheet(_ name: String, _ ids: [String]) async {
            for (n, chunk) in stride(from: 0, to: ids.count, by: 8).map({ Array(ids[$0..<min($0 + 8, ids.count)]) }).enumerated() {
                var images: [CGImage?] = []
                for id in chunk { images.append(try? await FeaturePrints.image(ofAsset: id, side: 256)) }
                BestShotSurvey.writeSheet(images, labels: chunk.map(label), to: sheets.appending(path: String(format: "%@-%02d.png", name, n)))
            }
        }
        let bySharp = result.features.sorted { $0.value.sharpness < $1.value.sharpness }.map(\.key).filter { byID[$0] != nil }
        await sheet("a-softest", Array(bySharp.prefix(32)))
        // Around candidate thresholds, to see where blur stops.
        for t in [30.0, 60, 100, 150] {
            let near = result.features.filter { abs($0.value.sharpness - t) < t * 0.1 }.map(\.key).sorted().prefix(16)
            await sheet(String(format: "b-sharp-%03.0f", t), Array(near))
        }
        let dark = result.features.sorted { $0.value.brightness < $1.value.brightness }.map(\.key)
        await sheet("c-darkest", Array(dark.prefix(16)))
        let docs = (result.categories[.documents] ?? []).map(\.localIdentifier)
        await sheet("d-documents", stride(from: 0, to: docs.count, by: max(1, docs.count / 24)).prefix(24).map { docs[$0] })
        let blurry = (result.categories[.blurry] ?? []).map(\.localIdentifier)
        await sheet("e-blurry", stride(from: 0, to: blurry.count, by: max(1, blurry.count / 32)).prefix(32).map { blurry[$0] })
        r.add("Sheets: \(sheets.path)")
    }
}
