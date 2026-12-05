import Foundation

/// M4 step 1 check: runs `SimilarityFinder` on the real library twice (cold, then from the
/// cache) and reports groups, keep-one totals and the video middle-frame correlations.
/// Read-only. Launch: `--spike --similar-check`.
public enum SimilarityCheck {
    public static func run(into r: SpikeReport, progress: @escaping @Sendable (String) -> Void) async {
        r.section("Similarity finder check")
        let assets: [AssetRecord]
        let finder: SimilarityFinder
        do {
            assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets
            finder = SimilarityFinder(store: try SimilarityStore())
        } catch { r.add("Setup: \(error)"); return }
        let byID = Dictionary(uniqueKeysWithValues: assets.map { ($0.localIdentifier, $0) })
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
}
