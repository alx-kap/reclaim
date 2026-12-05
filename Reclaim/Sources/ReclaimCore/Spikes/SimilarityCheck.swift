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
        if CommandLine.arguments.contains("--review-sheets") { await reviewSheets(into: r, assets: assets); return }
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

    /// The author's confirmed groups where they kept more than Reclaim suggested: contact sheets
    /// (rows of 8) with their marks and the neighbour print distance, plus distance stats.
    static func reviewSheets(into r: SpikeReport, assets: [AssetRecord]) async {
        r.section("Review sheets")
        let review = SimilarReview.load()
        let byID = Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) })
        guard let store = try? SimilarityStore() else { return }
        let sheets = ReclaimPaths.caches.appendingPathComponent("spikes/review-sheets", isDirectory: true)
        try? FileManager.default.removeItem(at: sheets)
        try? FileManager.default.createDirectory(at: sheets, withIntermediateDirectories: true)
        var n = 0
        for (_, d) in review.decisions.sorted(by: { $0.key < $1.key }) where d.isConfirmed && d.keep != d.suggested {
            let members = d.members.compactMap { byID[$0] }
            let entries = (try? store.entries(for: members)) ?? [:]
            var dists: [Double] = []
            for (a, b) in zip(members, members.dropFirst()) {
                if let pa = entries[a.localIdentifier]?.print, let pb = entries[b.localIdentifier]?.print, let x = pa.distance(to: pb) { dists.append(x) }
            }
            // First-to-last drift: how far the chain wandered.
            let drift = entries[members.first!.localIdentifier]?.print.flatMap { f in entries[members.last!.localIdentifier]?.print.flatMap { f.distance(to: $0) } } ?? -1
            let tag = d.keep.count == d.members.count ? "whole" : "more"
            r.add(String(format: "%02d %@ n=%d keep=%d · neighbour max %.2f mean %.2f · first-last %.2f", n, tag, members.count, d.keep.count,
                         dists.max() ?? 0, dists.isEmpty ? 0 : dists.reduce(0, +) / Double(dists.count), drift))
            for (row, chunk) in stride(from: 0, to: members.count, by: 8).map({ ($0 / 8, Array(members[$0..<min($0 + 8, members.count)])) }) where row < 3 {
                var images: [CGImage?] = []
                for a in chunk { images.append(try? await FeaturePrints.image(ofAsset: a.localIdentifier, side: 256)) }
                let labels = chunk.map { a -> String in
                    let i = members.firstIndex { $0.localIdentifier == a.localIdentifier }!
                    let mark = d.keep.contains(a.localIdentifier) ? "KEEP" : "remove"
                    let sug = d.suggested.contains(a.localIdentifier) ? " (Reclaim)" : ""
                    return "\(i + 1) \(mark)\(sug)" + (i > 0 && i - 1 < dists.count ? String(format: "\nd %.2f", dists[i - 1]) : "")
                }
                BestShotSurvey.writeSheet(images, labels: labels, to: sheets.appendingPathComponent(String(format: "%02d-%@-%d.png", n, tag, row)))
            }
            n += 1
        }
        r.add("Sheets: \(sheets.path)")

        // Re-split the reviewed groups under other rules. "Explained": every part holds at least
        // one photo the author kept (the new grouping matches their choice). "Split agreed": a
        // group they accepted with one keeper would now become several parts (more keepers).
        // The current scorer against the author's choices (decisions keep the suggestion they
        // were made with; this rescores the same members).
        var agreedNow = 0, counted = 0, exactKeepers = 0, coveredMore = 0, more = 0
        for d in review.decisions.values where d.isConfirmed && d.keep.count < d.members.count {
            let members = d.members.compactMap { byID[$0] }
            let feats = (try? store.features(for: members)) ?? [:]
            let g = ShotScorer.score(SimilarGroup(kind: byID[d.members[0]]?.mediaKind == .video ? .videos : .photos, assetIDs: d.members),
                                     assets: byID, features: feats)
            let now = Set(g.keepers.map(\.assetID))
            counted += 1
            if now == d.keep { agreedNow += 1 }
            if now.isSubset(of: d.keep) { exactKeepers += 1 }
            if d.keep != d.suggested { more += 1; if d.keep.isSubset(of: now) || now == d.keep { coveredMore += 1 } }
        }
        r.add("")
        r.add("Current scorer vs the review: exact \(agreedNow) of \(counted) · every suggested keeper also kept by the author \(exactKeepers) of \(counted) · disagreements now covered \(coveredMore) of \(more)")

        r.add("")
        r.add("Rules against the review (confirmed photo groups):")
        let reviewed = review.decisions.values.filter { $0.isConfirmed && byID[$0.members[0]]?.mediaKind == .image }
        for (t, drift) in [(0.45, nil), (0.40, nil), (0.45, 0.5), (0.40, 0.5), (0.40, 0.45), (0.35, 0.45)] as [(Double, Double?)] {
            var explainedMore = 0, more = 0, splitAgreed = 0, agreedN = 0, wholeParts = 0, whole = 0
            for d in reviewed {
                let members = d.members.compactMap { byID[$0] }
                let entries = (try? store.entries(for: members)) ?? [:]
                let parts = SimilarRuns.split(d.members, threshold: t, maxDrift: drift) { a, b in
                    entries[a]?.print.flatMap { pa in entries[b]?.print.flatMap { pa.distance(to: $0) } }
                }
                if d.keep.count == d.members.count { whole += 1; wholeParts += parts.count; continue }
                if d.keep == d.suggested { agreedN += 1; if parts.count > 1 { splitAgreed += 1 }; continue }
                more += 1
                if parts.count > 1 && parts.allSatisfy({ !d.keep.isDisjoint(with: $0) }) { explainedMore += 1 }
            }
            r.add(String(format: "  T %.2f drift %@: kept-more explained %d of %d · agreed groups split %d of %d · kept-whole groups → %d parts (from %d)",
                         t, drift.map { String(format: "%.2f", $0) } ?? "none", explainedMore, more, splitAgreed, agreedN, wholeParts, whole))
        }
    }
}
