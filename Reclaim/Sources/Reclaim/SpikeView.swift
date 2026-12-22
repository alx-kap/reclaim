import AppKit
import ReclaimCore
import SwiftUI

/// Runs the M1 spikes (S1–S4) when launched with `--spike` and writes a plain-text report to
/// ~/Library/Caches/Reclaim/spikes/. Launch: `open Reclaim.app --args --spike`.
/// Temporary: removed once M1's real scanners land.
struct SpikeView: View {
    @State private var status = "Starting…"
    @State private var report = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(status).font(.headline)
            ScrollView {
                Text(report).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Button("Allow Messages…") {
                    Task { if case .needs(let f) = MessagesAccess.check() { await MessagesAccessPanel.request(f) } }
                }
                Spacer()
            }
        }
        .padding()
        // Not `.task`: a scan read from a cancelled task ends silently, and one spike run came back
        // empty that way. Long work is owned by a Task outside the view's lifecycle.
        .onAppear { Task { await run() } }
    }

    private func run() async {
        let r = SpikeReport()
        r.add("# Reclaim spike report \(Date().formatted(.iso8601))")
        r.add("macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
        let skipPhotos = CommandLine.arguments.contains("--no-photos")
        let args = CommandLine.arguments
        if args.contains("--replace-test-set") || args.contains("--delete-replaced") || args.contains("--journal") {
            _ = await PhotoScanner.requestAccess()
            let crash = args.firstIndex(of: "--crash-at").flatMap { i in i + 1 < args.count ? ReplaceEngine.CrashPoint(rawValue: args[i + 1]) : nil }
            if args.contains("--delete-replaced") {
                await ReplaceRun.deleteOriginals(into: r, crashAt: crash)
            } else if args.contains("--journal") {
                ReplaceRun.report(into: r)
            } else {
                let preset: ReencodeProfile.Preset = args.contains("--small") ? .small : args.contains("--high") ? .high : .balanced
                await ReplaceRun.replace(into: r, preset: preset, crashAt: crash) { text in Task { @MainActor in status = text } }
            }
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--import-test-set") || CommandLine.arguments.contains("--remove-test-set")
            || CommandLine.arguments.contains("--check-test-set") {
            _ = await PhotoScanner.requestAccess()
            if CommandLine.arguments.contains("--check-test-set") {
                TestSetImporter.checkSet(into: r)
            } else if CommandLine.arguments.contains("--remove-test-set") {
                await TestSetImporter.removeSet(into: r)
            } else {
                let limit = args.firstIndex(of: "--count").flatMap { i in i + 1 < args.count ? Int(args[i + 1]) : nil }
                await TestSetImporter.importSet(into: r, limit: limit) { text in Task { @MainActor in status = text } }
            }
            report = r.text
            save(r)
            return
        }
        if args.contains("--cancel-check") {
            _ = await PhotoScanner.requestAccess()
            await CancelCheck.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--gone-detail") {
            await GoneDetail.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--gone-report") {
            await GoneReport.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--storage-list-probe") {
            await StorageListProbe.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--photos-db-probe") {
            _ = await PhotoScanner.requestAccess()
            await PhotosDBProbe.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--similar-test-set") {
            _ = await PhotoScanner.requestAccess()
            let count = args.firstIndex(of: "--count").flatMap { i in i + 1 < args.count ? Int(args[i + 1]) : nil } ?? 10
            await SimilarTestSet.importSet(into: r, photoGroups: count) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if args.contains("--clutter-test-set") {
            _ = await PhotoScanner.requestAccess()
            let count = args.firstIndex(of: "--count").flatMap { i in i + 1 < args.count ? Int(args[i + 1]) : nil } ?? 3
            await ClutterTestSet.importSet(into: r, perCategory: count) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if args.contains("--clutter-survey") {
            _ = await PhotoScanner.requestAccess()
            await ClutterSurvey.run(into: r) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if args.contains("--similar-check") {
            _ = await PhotoScanner.requestAccess()
            await SimilarityCheck.run(into: r, scoring: args.contains("--score")) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if args.contains("--best-shot-survey") {
            _ = await PhotoScanner.requestAccess()
            let count = args.firstIndex(of: "--count").flatMap { i in i + 1 < args.count ? Int(args[i + 1]) : nil }
            await BestShotSurvey.run(into: r, runLimit: count) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if args.contains("--duplication-report") {
            _ = await PhotoScanner.requestAccess()
            await DuplicationReport.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--export-check") {
            await ExportCheck.run(into: r)
            report = r.text
            save(r)
            return
        }
        if args.contains("--match-photos") {
            _ = await PhotoScanner.requestAccess()
            let count = args.contains("--all") ? nil : args.firstIndex(of: "--count").flatMap { i in i + 1 < args.count ? Int(args[i + 1]) : nil } ?? 300
            await PhotosMatchCheck.run(into: r, count: count) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--carryover") {
            await CarryOverCheck.run(into: r) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--compare-encoders") {
            _ = await PhotoScanner.requestAccess()
            await EncoderComparison.run(into: r, sweep: CommandLine.arguments.contains("--sweep")) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--calibrate") {
            _ = await PhotoScanner.requestAccess()
            await CalibrationRun.run(into: r) { text in Task { @MainActor in status = text } }
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--export") {
            do {
                let indexer = AuditIndexer(store: try IndexStore())
                let p = try indexer.cachedPhotos(), m = try indexer.cachedMessages()
                let input = AuditExport.Input(
                    assets: p.assets, photos: PhotosBreakdown(assets: p.assets),
                    messages: MessagesBreakdown(attachments: m.attachments, conversations: m.conversations),
                    levers: SavingsEstimator().levers(assets: p.assets, attachments: m.attachments),
                    appleFiguresGB: [("Photos", 400), ("Messages", 217)])
                let dir = ReclaimPaths.caches.appending(path: "spikes/export-check")
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let folder = try AuditExport.write(input, to: dir) { $0.identifier }
                r.add("Exported to \(folder.path)")
            } catch {
                r.add("Export failed: \(error)")
            }
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--estimate") {
            EstimateCheck.run(into: r)
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--index") {
            status = "Indexing…"
            _ = await PhotoScanner.requestAccess()
            await IndexCheck.run(into: r)
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--scan-messages") {
            status = "Running MessagesScanner…"
            await MessagesScannerCheck.run(into: r)
            report = r.text
            save(r)
            return
        }
        if CommandLine.arguments.contains("--scan-photos") {
            status = "Running PhotoScanner…"
            _ = await PhotoScanner.requestAccess()
            await PhotoScannerCheck.run(into: r)
            report = r.text
            save(r)
            return
        }

        status = "Requesting Photos access…"
        if !skipPhotos { _ = await PhotosProbe.requestAccess() }
        status = "Requesting Contacts access…"
        var resolver: ContactNameResolver?
        if await ContactNameResolver.requestAccess() {
            let c = ContactNameResolver()
            let t = ContinuousClock().now
            if (try? c.load()) != nil {
                resolver = c
                r.add("Contacts load time: \(ContinuousClock().now - t)")
            }
        }

        status = "Messages…"
        await Task.detached { MessagesProbe.run(into: r, contacts: resolver) }.value
        report = r.text
        if !skipPhotos {
            status = "Scanning Photos…"
            await Task.detached {
                PhotosProbe.run(into: r) { done, total in
                    if done % 5000 == 0 || done == total {
                        Task { @MainActor in status = "Scanning Photos… \(done)/\(total)" }
                    }
                }
            }.value
        }
        report = r.text
        save(r)
    }

    private func save(_ r: SpikeReport) {
        let dir = ReclaimPaths.caches.appending(path: "spikes")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appending(path: "report-\(Int(Date().timeIntervalSince1970)).txt")
        try? r.text.write(to: file, atomically: true, encoding: .utf8)
        status = "Done — \(file.path)"
    }
}
