import Foundation

/// M3 spike: fixed average bitrate (the current table) vs VideoToolbox constant quality, on the
/// same 4K/1080p videos the calibration run picks, plus a parallel-encode timing test.
/// Read-only for Photos. Originals are kept in ~/Library/Caches/Reclaim/work/compare-originals
/// so the run can be repeated without downloading again; encodes are deleted after measuring.
/// Stills go to ~/Library/Caches/Reclaim/calibration/compare/.
public enum EncoderComparison {
    struct Mode {
        let name: String
        let settings: (VideoInfo) -> VideoReencoder.Settings
    }

    public static let defaultQualities: [Double] = [0.45, 0.55, 0.65, 0.75]
    /// Finer steps over the useful range found by the first comparison (2026-12-04).
    public static let sweepQualities: [Double] = [0.45, 0.475, 0.50, 0.525, 0.55, 0.575]

    static func modes(_ qualities: [Double], baseline: Bool) -> [Mode] {
        (baseline ? [Mode(name: "ABR table", settings: { .legacyBitrate(for: $0) })] : [])
            + qualities.map { q in Mode(name: String(format: "CQ %.3f", q), settings: { _ in .init(quality: q) }) }
    }

    struct Row {
        let sample: Int
        let mode: String
        let ratio: Double
        let psnrMin: Double, psnrMean: Double
        let ssimMin: Double, ssimMean: Double
        let seconds: Double
        let speed: Double   // video seconds per wall second
    }

    /// `sweep`: finer constant-quality steps only, without the bitrate baseline and the parallel test.
    public static func run(into r: SpikeReport, sweep: Bool = false, status: @escaping @Sendable (String) -> Void) async {
        let modes = modes(sweep ? sweepQualities : defaultQualities, baseline: !sweep)
        r.section(sweep ? "M3 constant-quality sweep (4K + 1080p)"
                        : "M3 encoder comparison — fixed bitrate vs constant quality (4K + 1080p)")
        r.add("Quality measured on luma at up to 1920 px, 8 frames per video; HDR tone-mapped the same way for both files.")
        let stills = ReclaimPaths.caches.appending(path: "calibration/compare")
        let originals = ReclaimPaths.work.appending(path: "compare-originals")
        let scratch = ReclaimPaths.work.appending(path: "compare")
        for d in [stills, originals, scratch] { try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true) }
        defer { try? FileManager.default.removeItem(at: scratch) }

        let picks: [AssetRecord]
        let classBytes: [BitrateTable.Resolution: Int64]
        do { (picks, classBytes) = try samplePicks() } catch { r.add("No index: \(error)"); return }
        r.add("Sample: \(picks.count) videos")

        // 1. Download (or reuse) originals.
        var files: [(Int, URL, VideoInfo, BitrateTable.Resolution)] = []
        for (n, a) in picks.enumerated() {
            if Task.isCancelled { return }
            let dir = originals.appending(path: a.localIdentifier.replacingOccurrences(of: "/", with: "_"))
            do {
                let existing = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.first
                let src: URL
                if let existing { src = existing } else {
                    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                    src = try await OriginalDownloader.downloadVideo(localIdentifier: a.localIdentifier, to: dir) { p in
                        status("Video \(n + 1)/\(picks.count): downloading \(Int(p * 100))%")
                    }
                }
                let info = try await VideoInfo.probe(src)
                files.append((n + 1, src, info, BitrateTable.Resolution(width: info.width, height: info.height)))
            } catch {
                r.add("\(n + 1) | download failed: \(error)")
            }
        }
        r.add("")
        r.add("Videos: # | class | fps | HDR | DV | MB | source Mbps | seconds")
        for (n, _, info, cls) in files {
            r.add("\(n) | \(cls.rawValue) | \(String(format: "%.0f", info.frameRate)) | \(info.isHDR ? "yes" : "no") | \(info.hasDolbyVision ? "yes" : "no") | \(info.fileBytes / 1_000_000) | \(String(format: "%.0f", info.videoBitrate / 1e6)) | \(String(format: "%.0f", info.duration))")
        }

        // 2. Every mode on every video.
        r.add("")
        r.add("Per encode: # | mode | ratio | PSNR min/mean | SSIM min/mean | encode s | × realtime")
        var rows: [Row] = []
        for (n, src, info, _) in files {
            for mode in modes {
                if Task.isCancelled { return }
                status("Video \(n): \(mode.name)")
                let out = scratch.appending(path: "\(n)-\(UUID().uuidString).mov")
                defer { try? FileManager.default.removeItem(at: out) }
                do {
                    var s = mode.settings(info)
                    s.maximumOutputRatio = 10   // measure everything here
                    let res = try await VideoReencoder.encode(src, to: out, settings: s)
                    let q = try await VideoQuality.compare(src, out, samples: 8, maxDimension: 1920)
                    let tag = mode.name.replacingOccurrences(of: " ", with: "-")
                    try? await VideoQuality.sideBySide(src, out, to: stills.appending(path: "sample-\(n)-\(tag).png"))
                    let row = Row(sample: n, mode: mode.name, ratio: res.ratio, psnrMin: q.minimum, psnrMean: q.mean,
                                  ssimMin: q.ssimMinimum, ssimMean: q.ssimMean, seconds: res.seconds,
                                  speed: info.duration / max(res.seconds, 0.001))
                    rows.append(row)
                    r.add("\(n) | \(mode.name) | \(String(format: "%.2f", row.ratio)) | \(String(format: "%.1f/%.1f", row.psnrMin, row.psnrMean)) | \(String(format: "%.4f/%.4f", row.ssimMin, row.ssimMean)) | \(String(format: "%.1f", row.seconds)) | \(String(format: "%.1f", row.speed))")
                } catch is CancellationError { return } catch {
                    r.add("\(n) | \(mode.name) | failed: \(error)")
                }
            }
        }

        // 3. Summary per mode, with a library projection from the measured ratio per class.
        r.add("")
        r.add("Summary: mode | total ratio | worst PSNR | worst SSIM | mean SSIM | total encode s | projected saving (4K+1080p)")
        let totalIn = Double(files.reduce(Int64(0)) { $0 + $1.2.fileBytes })
        for mode in modes {
            let mr = rows.filter { $0.mode == mode.name }
            guard !mr.isEmpty else { continue }
            var outBytes = 0.0
            var classRatios: [BitrateTable.Resolution: [Double]] = [:]
            for row in mr {
                guard let f = files.first(where: { $0.0 == row.sample }) else { continue }
                outBytes += Double(f.2.fileBytes) * row.ratio
                classRatios[f.3, default: []].append(row.ratio)
            }
            var projected = 0.0
            for (cls, ratios) in classRatios {
                projected += Double(classBytes[cls] ?? 0) * (1 - ratios.reduce(0, +) / Double(ratios.count))
            }
            r.add("\(mode.name) | \(String(format: "%.2f", outBytes / totalIn)) | \(String(format: "%.1f", mr.map(\.psnrMin).min()!)) | \(String(format: "%.4f", mr.map(\.ssimMin).min()!)) | \(String(format: "%.4f", mr.map(\.ssimMean).reduce(0, +) / Double(mr.count))) | \(String(format: "%.0f", mr.map(\.seconds).reduce(0, +))) | \(SpikeReport.gb(Int64(projected)))")
        }

        // 4. Parallelism: the same CQ encode of every video, 1, 2 and 3 at a time.
        if sweep { r.add(""); r.add("Stills: \(stills.path) (sample-N-MODE.png; left original, right encode)"); return }
        r.add("")
        r.add("Parallel encodes (CQ 0.65, all videos): at a time | wall s | speed-up vs 1")
        var base = 0.0
        for width in [1, 2, 3] {
            if Task.isCancelled { return }
            status("Parallel test: \(width) at a time")
            let start = Date()
            await withTaskGroup(of: Void.self) { group in
                var next = 0
                func add() {
                    guard next < files.count else { return }
                    let (n, src, _, _) = files[next]; next += 1
                    group.addTask {
                        let out = scratch.appending(path: "p\(width)-\(n).mov")
                        var s = VideoReencoder.Settings(quality: 0.65); s.maximumOutputRatio = 10
                        _ = try? await VideoReencoder.encode(src, to: out, settings: s)
                        try? FileManager.default.removeItem(at: out)
                    }
                }
                for _ in 0..<width { add() }
                while await group.next() != nil { add() }
            }
            let wall = Date().timeIntervalSince(start)
            if width == 1 { base = wall }
            r.add("\(width) | \(String(format: "%.0f", wall)) | \(String(format: "%.2f", base / wall))")
        }
        r.add("")
        r.add("Stills: \(stills.path) (sample-N-MODE.png; left original, right encode)")
    }

    /// Same picks as CalibrationRun (4 per class, 40–500 MB, spread over time), 4K and 1080p only.
    static func samplePicks() throws -> ([AssetRecord], [BitrateTable.Resolution: Int64]) {
        let estimator = SavingsEstimator()
        let assets = try AuditIndexer(store: try IndexStore()).cachedPhotos().assets
        var byClass: [BitrateTable.Resolution: [(AssetRecord, Int64)]] = [:]
        for a in assets where a.source == .userLibrary && a.mediaKind == .video {
            let lever = estimator.reencodeVideos([a])
            guard lever.candidateCount == 1 else { continue }
            byClass[BitrateTable.Resolution(width: a.pixelWidth, height: a.pixelHeight), default: []].append((a, lever.candidateBytes))
        }
        var picks: [AssetRecord] = []
        var classBytes: [BitrateTable.Resolution: Int64] = [:]
        for cls in [BitrateTable.Resolution.uhd4K, .hd1080] {
            let all = byClass[cls] ?? []
            classBytes[cls] = all.reduce(0) { $0 + $1.1 }
            let pool = all.filter { $0.1 >= 40_000_000 && $0.1 <= 500_000_000 }
                .sorted { ($0.0.creationDate ?? .distantPast) < ($1.0.creationDate ?? .distantPast) }
            guard !pool.isEmpty else { continue }
            let k = min(4, pool.count)
            for i in 0..<k { picks.append(pool[(i * pool.count + pool.count / 2) / k].0) }
        }
        return (picks, classBytes)
    }
}
