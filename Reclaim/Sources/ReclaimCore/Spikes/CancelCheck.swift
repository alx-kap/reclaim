import Foundation
import Photos

/// Dev check (`--spike --cancel-check`): runs the real engine on one test copy, cancels in each
/// phase before anything is added to Photos, and checks that no temp files and no new item
/// remain. Uses its own journal and work folder; Photos is only read.
public enum CancelCheck {
    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var task: Task<Void, Never>?
        private var at: Date?
        func set(_ t: Task<Void, Never>) { lock.withLock { task = t; if at != nil { t.cancel() } } }
        func cancel() { lock.withLock { guard at == nil else { return }; at = Date(); task?.cancel() } }
        var cancelledAt: Date? { lock.withLock { at } }
    }

    /// Cancels the download of one iCloud-only video, right away and partway (read-only for Photos).
    private static func downloads(into r: SpikeReport) async {
        r.section("Cancel a download")
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        var id: String?
        PHAsset.fetchAssets(with: .video, options: options).enumerateObjects { a, _, stop in
            guard let video = PHAssetResource.assetResources(for: a).first(where: { $0.type == .video }),
                  let bytes = ResourceSize.bytes(of: video), (100_000_000...400_000_000).contains(bytes) else { return }
            id = a.localIdentifier; stop.pointee = true
        }
        guard let id else { r.add("No video of a suitable size."); return }
        for immediately in [true, false] {
            let dir = ReclaimPaths.work.appending(path: "cancel-check-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: dir) }
            let box = Box()
            let task = Task {
                do {
                    _ = try await OriginalDownloader.downloadVideo(localIdentifier: id, to: dir) { if $0 > 0.05 { box.cancel() } }
                    r.add("Download finished before it could be cancelled")
                } catch { r.add("Ended with \(type(of: error))") }
            }
            box.set(task)
            if immediately { box.cancel() }
            await task.value
            let seconds = box.cancelledAt.map { Date().timeIntervalSince($0) } ?? -1
            let left = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
            r.add("\(immediately ? "Right away" : "Partway"): stopped in \(String(format: "%.2f", seconds)) s; files left: \(left.count)"
                  + (left.isEmpty && seconds >= 0 ? " OK" : " FAILED"))
        }
    }

    public static func run(into r: SpikeReport) async {
        await downloads(into: r)
        r.section("Cancel in each phase")
        let root = ReclaimPaths.work.appending(path: "cancel-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        do {
            let journal = try ReplaceJournal(url: root.appending(path: "journal.sqlite"))
            var options = ReplaceEngine.Options()
            options.workRoot = root.appending(path: "replace")
            let engine = ReplaceEngine(journal: journal, options: options)
            let ids = try ReencodeCandidates.load(scope: .testSet, journal: journal)
                // The engine clears an item's preview; leave copies that have one alone.
                .filter { $0.excludedBecause == nil && !FileManager.default.fileExists(atPath: ReencodePreview.directory($0.id).path) }
                .sorted { $0.bytes < $1.bytes }.map(\.id)
            guard let id = ids.first else { r.add("No usable test copy."); return }
            func videos() -> Int { PHAsset.fetchAssets(with: .video, options: nil).count }
            let before = videos()
            for phase in [ReplaceEngine.Progress.Phase.downloading, .encoding, .checkingFile] {
                let batch = try engine.plan([id], preset: .balanced)
                guard let item = try journal.items(batch: batch).first, item.state == .planned else { r.add("Not planned"); return }
                let box = Box()
                let task = Task { await engine.run(itemID: item.id) { p in
                    // Partway into phases that report progress, at the start of the others.
                    if p.phase == phase, phase != .encoding || (p.fraction ?? 0) > 0.2 { box.cancel() }
                } }
                box.set(task)
                await task.value
                let seconds = box.cancelledAt.map { Date().timeIntervalSince($0) } ?? -1
                let stopped = try journal.latest(forSource: id)?.state.rawValue ?? "?"
                let final = try engine.cancel(itemID: item.id)
                let left = (try? FileManager.default.subpathsOfDirectory(atPath: options.workRoot.path)) ?? []
                r.add("\(phase.rawValue): stopped in \(String(format: "%.2f", seconds)) s at \(stopped) → \(final.rawValue); files left: \(left.count)"
                      + (final == .cancelled && left.isEmpty && seconds >= 0 ? " OK" : " FAILED"))
            }
            let after = videos()
            r.add("Videos in the library: \(before) → \(after)" + (before == after ? " OK" : " FAILED"))
        } catch {
            r.add("Failed: \(error)")
        }
    }
}
