import Foundation

/// M3 step 1: encode a sample of real videos to calibrate the bitrate table. Read-only for
/// Photos: originals are copied to the work folder, encoded there and deleted. Side-by-side
/// stills are kept in ~/Library/Caches/Reclaim/calibration/ for visual comparison.
public enum CalibrationRun {
    struct Sample {
        let asset: AssetRecord
        let original: Int64
        let estimatedSaving: Int64   // what SavingsEstimator assumed (60 fps targets)
    }

    public static func run(into r: SpikeReport, perClass: Int = 4, status: @escaping @Sendable (String) -> Void) async {
        r.section("M3 calibration — real videos, legacy bitrate table")
        let stills = ReclaimPaths.caches.appending(path: "calibration")
        try? FileManager.default.createDirectory(at: stills, withIntermediateDirectories: true)
        let estimator = SavingsEstimator()
        let assets: [AssetRecord]
        do { assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets } catch {
            r.add("No index: \(error)"); return
        }

        // Candidates the estimator would re-encode, grouped by resolution class.
        var byClass: [BitrateTable.Resolution: [Sample]] = [:]
        for a in assets where a.source == .userLibrary && a.mediaKind == .video {
            let lever = estimator.reencodeVideos([a])
            guard lever.candidateCount == 1 else { continue }
            let cls = BitrateTable.Resolution(width: a.pixelWidth, height: a.pixelHeight)
            byClass[cls, default: []].append(Sample(asset: a, original: lever.candidateBytes, estimatedSaving: lever.estimatedBytes))
        }
        r.add("Candidates by class: " + BitrateTable.Resolution.allCases.map { "\($0.rawValue) \(byClass[$0]?.count ?? 0)" }.joined(separator: ", "))

        // Pick evenly across time within 40–500 MB to keep downloads modest.
        var picks: [Sample] = []
        for cls in BitrateTable.Resolution.allCases {
            let pool = (byClass[cls] ?? []).filter { $0.original >= 40_000_000 && $0.original <= 500_000_000 }
                .sorted { ($0.asset.creationDate ?? .distantPast) < ($1.asset.creationDate ?? .distantPast) }
            guard !pool.isEmpty else { continue }
            let k = min(perClass, pool.count)
            for i in 0..<k { picks.append(pool[(i * pool.count + pool.count / 2) / k]) }
        }
        let total = picks.count
        r.add("Sample: \(total) videos, \(SpikeReport.gb(picks.reduce(0) { $0 + $1.original })) to download")
        r.add("")
        r.add("# | class | year | codec | fps | HDR | DV | orig MB | out MB | ratio | est. saving MB | real saving MB | PSNR mean/min | encode s | dropped tracks")

        var ratiosByClass: [BitrateTable.Resolution: [Double]] = [:]
        var fpsSeen: [String: Int] = [:]
        let work = ReclaimPaths.work.appending(path: "calibration")
        for (n, s) in picks.enumerated() {
            if Task.isCancelled { break }
            let dir = work.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: dir) }
            do {
                status("Video \(n + 1)/\(picks.count): downloading…")
                let src = try await OriginalDownloader.downloadVideo(localIdentifier: s.asset.localIdentifier, to: dir) { p in
                    status("Video \(n + 1)/\(total): downloading \(Int(p * 100))%")
                }
                let info = try await VideoInfo.probe(src)
                fpsSeen[String(Int(info.frameRate.rounded())), default: 0] += 1
                status("Video \(n + 1)/\(picks.count): encoding…")
                let out = dir.appending(path: "out.mov")
                let cls = BitrateTable.Resolution(width: info.width, height: info.height)
                let result: VideoReencoder.Result
                do {
                    result = try await VideoReencoder.encode(src, to: out, settings: .legacyBitrate(for: info)) { p in
                        status("Video \(n + 1)/\(total): encoding \(Int(p * 100))%")
                    }
                } catch VideoReencoder.EncodeError.notSmaller(let ratio) {
                    r.add("\(n + 1) | \(cls.rawValue) | \(info.codec) \(String(format: "%.2f", info.frameRate)) fps | refused: output \(Int(ratio * 100))% of input")
                    ratiosByClass[cls, default: []].append(1)
                    continue
                }
                status("Video \(n + 1)/\(picks.count): comparing…")
                let q = try await VideoQuality.compare(src, out)
                try? await VideoQuality.sideBySide(src, out, to: stills.appending(path: "sample-\(n + 1).png"))
                ratiosByClass[cls, default: []].append(result.ratio)
                let year = s.asset.creationDate.map { Calendar.current.component(.year, from: $0) } ?? 0
                r.add([
                    "\(n + 1)", cls.rawValue, "\(year)", info.codec, String(format: "%.2f", info.frameRate),
                    info.isHDR ? "yes" : "no", info.hasDolbyVision ? "yes" : "no",
                    "\(result.inputBytes / 1_000_000)", "\(result.outputBytes / 1_000_000)",
                    String(format: "%.2f", result.ratio), "\(s.estimatedSaving / 1_000_000)",
                    "\((result.inputBytes - result.outputBytes) / 1_000_000)",
                    String(format: "%.1f/%.1f", q.mean, q.minimum), String(format: "%.0f", result.seconds),
                    result.droppedTracks.joined(separator: "+"),
                ].joined(separator: " | "))
            } catch is CancellationError {
                r.add("\(n + 1) | cancelled"); break
            } catch {
                r.add("\(n + 1) | failed: \(error)")
            }
        }

        r.add("")
        r.add("Frame rates seen: " + fpsSeen.sorted { $0.key < $1.key }.map { "\($0.key) fps × \($0.value)" }.joined(separator: ", "))
        // Project the measured ratios onto every candidate of the same class.
        var projected: Int64 = 0, estimated: Int64 = 0
        for (cls, samples) in byClass {
            let est = samples.reduce(Int64(0)) { $0 + $1.estimatedSaving }
            estimated += est
            if let rs = ratiosByClass[cls], !rs.isEmpty {
                let mean = rs.reduce(0, +) / Double(rs.count)
                let bytes = samples.reduce(Int64(0)) { $0 + $1.original }
                let p = Int64(Double(bytes) * (1 - mean))
                projected += p
                r.add("\(cls.rawValue): measured mean ratio \(String(format: "%.2f", mean)) over \(rs.count) → \(SpikeReport.gb(p)) saving (estimator said \(SpikeReport.gb(est)))")
            } else {
                projected += est
                r.add("\(cls.rawValue): no sample; keeping the estimate \(SpikeReport.gb(est))")
            }
        }
        r.add("Library projection: \(SpikeReport.gb(projected)) (estimator: \(SpikeReport.gb(estimated)))")
        r.add("Side-by-side stills: \(stills.path)")
    }
}
