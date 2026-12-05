import CoreGraphics
import Foundation

/// M4 step 1 check: runs `SimilarityFinder` on the real library twice (cold, then from the
/// cache) and reports groups, keep-one totals and the video middle-frame correlations.
/// Read-only. Launch: `--spike --similar-check`.
public enum SimilarityCheck {
    public static func run(into r: SpikeReport, scoring: Bool = false, progress: @escaping @Sendable (String) -> Void) async {
        r.section("Similarity finder check")
        let assets: [AssetRecord]
        let finder: SimilarityFinder
        do {
            assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets
            finder = SimilarityFinder(store: try SimilarityStore())
        } catch { r.add("Setup: \(error)"); return }
        let byID = Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) })
        if scoring { await score(into: r, assets: assets, finder: finder, progress: progress); return }
        for pass in ["first", "cached"] {
            let start = ContinuousClock.now
            let result: SimilarityFinder.Result
            do {
                result = try await finder.run(assets: assets) { p in progress("\(pass): \(p.phase.rawValue) \(p.done)/\(p.total)") }
            } catch { r.add("\(pass) run: \(error)"); return }
            r.add("")
            r.add("Run (\(pass)): \(SpikeReport.secs(ContinuousClock.now - start)), failed renders \(result.failed)")
            for (label, groups) in [("Similar photos", result.photoGroups), ("Duplicate videos", result.videoGroups)] {
                let members = groups.map { $0.assetIDs.compactMap { byID[$0] } }
                let extra = members.reduce(Int64(0)) { $0 + $1.reduce(0) { $0 + $1.knownBytes } - ($1.map(\.knownBytes).max() ?? 0) }
                let sizes = Dictionary(grouping: members, by: { min($0.count, 6) }).mapValues(\.count).sorted { $0.key < $1.key }
                r.add("  \(label): \(groups.count) groups, \(members.reduce(0) { $0 + $1.count }) items, keep-one \(SpikeReport.gb(extra)); sizes \(sizes.map { "\($0.key == 6 ? "6+" : "\($0.key)"):\($0.value)" }.joined(separator: " "))")
            }
            if pass == "first" {
                r.add("  Middle-frame correlation of poster-matched pairs: " + BestShotSurvey.quantiles(result.middleCorrelations)
                      + " · below 0.98: \(result.middleCorrelations.filter { $0 < 0.98 }.count)")
                for g in result.videoGroups {
                    let xs = g.assetIDs.compactMap { byID[$0] }
                    r.add("    \(String(format: "%.1f", xs[0].duration)) s · " + xs.map {
                        "\($0.creationDate!.formatted(.iso8601.year().month().day())) \(SpikeReport.gb($0.knownBytes))"
                    }.joined(separator: " | "))
                }
            }
        }
    }

    /// M4 step 2: score every group, report the picks and write contact sheets (keeper first).
    static func score(into r: SpikeReport, assets: [AssetRecord], finder: SimilarityFinder,
                      progress: @escaping @Sendable (String) -> Void) async {
        r.section("Best shot scoring")
        let byID = Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) })
        let start = ContinuousClock.now
        let scored: [ScoredGroup]
        let features: [String: ShotFeatures]
        do {
            let result = try await finder.run(assets: assets)
            features = try await finder.features(for: result.photoGroups, assets: byID) { p in progress("features \(p.done)/\(p.total)") }
            scored = try await finder.scored(result, assets: assets)
        } catch { r.add("Run: \(error)"); return }
        r.add("Time: \(SpikeReport.secs(ContinuousClock.now - start)) · features for \(features.count) photos")

        let all = Array(features.values)
        let faces = all.flatMap(\.faces)
        r.add("Photos with faces: \(all.filter { !$0.faces.isEmpty }.count) of \(all.count); faces \(faces.count)")
        r.add("Eye opening: " + BestShotSurvey.quantiles(faces.compactMap(\.eyeOpening)) + " · below \(ShotScorer.closedEyes): \(faces.compactMap(\.eyeOpening).filter { $0 < ShotScorer.closedEyes }.count)")
        r.add("Face quality: " + BestShotSurvey.quantiles(faces.compactMap(\.quality)))
        r.add("Aesthetics: " + BestShotSurvey.quantiles(all.compactMap(\.aesthetics)) + " · utility \(all.filter(\.isUtility).count)")
        r.add("Highlights clipped: " + BestShotSurvey.quantiles(all.map(\.highlights)))

        for kind in [SimilarGroup.Kind.photos, .videos] {
            let gs = scored.filter { $0.group.kind == kind }
            let proposedBytes = gs.reduce(Int64(0)) { $0 + $1.proposed.reduce(0) { $0 + (byID[$1.assetID]?.knownBytes ?? 0) } }
            let protectedKeep = gs.filter { $0.picks.contains(where: \.isProtected) }.count
            let nothing = gs.filter { $0.proposed.isEmpty }.count
            r.add("")
            r.add("\(kind.rawValue): \(gs.count) groups · proposed for removal \(gs.reduce(0) { $0 + $1.proposed.count }) items, \(SpikeReport.gb(proposedBytes)) · groups decided by the person's own choices \(protectedKeep) · nothing to remove \(nothing)")
            let reasons = Dictionary(grouping: gs.flatMap { $0.keepers.flatMap(\.reasons) }, by: { $0 }).mapValues(\.count)
            r.add("  keeper reasons: " + ShotPick.Reason.allCases.compactMap { x in reasons[x].map { "\(x.label) \($0)" } }.joined(separator: " · "))
            let noReason = gs.filter { $0.keepers.allSatisfy { $0.reasons.isEmpty } }.count
            r.add("  keepers with no reason: \(noReason)")
        }

        // Contact sheets: 30 photo groups spread over the list, plus 10 where someone blinked.
        let sheets = ReclaimPaths.caches.appendingPathComponent("spikes/best-shot-picks", isDirectory: true)
        try? FileManager.default.removeItem(at: sheets)
        try? FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
        let photoGroups = scored.filter { $0.group.kind == .photos && $0.picks.count <= 8 && !$0.proposed.isEmpty }
        let step = max(1, photoGroups.count / 30)
        var chosen = photoGroups.enumerated().filter { $0.offset % step == 0 }.prefix(30).map { ("pick", $0.element) }
        let blinks = photoGroups.filter { g in g.picks.contains { features[$0.assetID]?.faces.contains { ($0.eyeOpening ?? 1) < ShotScorer.closedEyes } == true } }
        chosen += blinks.prefix(10).map { ("blink", $0) }
        for (n, (label, g)) in chosen.enumerated() {
            var images: [CGImage?] = []
            for p in g.picks { images.append(try? await FeaturePrints.image(ofAsset: p.assetID, side: 256)) }
            let captions = g.picks.map { p -> String in
                let f = features[p.assetID]
                let eyes = f?.faces.compactMap(\.eyeOpening).map { String(format: "%.2f", $0) }.joined(separator: ",") ?? ""
                let head = (p.isKeeper ? "KEEP " : "") + String(format: "%.2f", p.score)
                let detail = String(format: "s%.0f a%.2f", f?.sharpness ?? 0, f?.aesthetics ?? 0) + (eyes.isEmpty ? "" : " e" + eyes)
                return head + " " + p.reasons.map(\.label).joined(separator: ", ") + "\n" + detail
            }
            BestShotSurvey.writeSheet(images, labels: captions, to: sheets.appendingPathComponent(String(format: "%@-%02d.png", label, n)))
        }
        r.add("")
        r.add("Contact sheets: \(sheets.path) (\(chosen.count))")
    }
}
