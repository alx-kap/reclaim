import Foundation

/// M2 spike: runs `AttachmentExporter` on one small real conversation into
/// ~/Library/Caches/Reclaim/export-test and checks every copy against its source (size and
/// SHA-256). Read-only for Messages. Report has counts only. Launch: `--spike --export-check`.
public enum ExportCheck {
    public static func run(into r: SpikeReport) async {
        r.section("Save before deleting — export check")
        let atts: [AttachmentRecord]
        do { atts = try AuditIndexer(store: try IndexStore()).cachedMessages().attachments } catch { r.add("Index: \(error)"); return }
        let byChat = Dictionary(grouping: atts.filter { $0.chatRowID != nil && $0.kind != .linkPreview }, by: { $0.chatRowID! })
        // Smallest conversation with 5–40 local attachments, including a Live Photo if possible.
        let candidates = byChat.values.filter { xs in (5...40).contains(xs.filter(\.isOnDisk).count) }
            .sorted { ($0.contains { $0.livePhotoVideoBytes > 0 } ? 0 : 1, $0.reduce(0) { $0 + $1.bytes }) <
                      ($1.contains { $0.livePhotoVideoBytes > 0 } ? 0 : 1, $1.reduce(0) { $0 + $1.bytes }) }
        guard let chat = candidates.first else { r.add("No suitable conversation"); return }
        let items = chat.map { AttachmentExporter.Item(attachment: $0, conversation: "Test conversation", sender: $0.isFromMe ? "Me" : "Them", inPhotos: false) }
        let out = ReclaimPaths.caches.appending(path: "export-test")
        try? FileManager.default.removeItem(at: out)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        do {
            let t = ContinuousClock().now
            let res = try await AttachmentExporter.export(items, to: out)
            r.add("Exported \(res.exported) of \(items.count) (\(res.notOnMac) not on this Mac), \(SpikeReport.gb(res.bytes)), failures \(res.failures.count), \(ContinuousClock().now - t)")
            let rows = try String(contentsOf: res.folder.appending(path: "manifest.csv"), encoding: .utf8).split(separator: "\n").dropFirst()
            var ok = 0, bad = 0, live = 0
            for row in rows {
                let cols = row.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard cols.count >= 8 else { bad += 1; continue }
                let copy = res.folder.appending(path: cols[3]), source = URL(fileURLWithPath: cols[4])
                if source.pathExtension.lowercased() == "mov", chat.contains(where: { $0.kind == .image && $0.path.map { URL(fileURLWithPath: $0).deletingLastPathComponent() == source.deletingLastPathComponent() } ?? false }) { live += 1 }
                if try AttachmentExporter.sha256(source) == cols[6], try AttachmentExporter.sha256(copy) == cols[6] { ok += 1 } else { bad += 1 }
            }
            r.add("Manifest rows \(rows.count): hash matches source \(ok), mismatches \(bad), Live Photo videos \(live)")
            r.add("Folder: \(res.folder.path)")
        } catch { r.add("Export failed: \(error)") }
    }
}
