import Foundation

/// M2 check: which attachments from the last scan are gone from chat.db now, with conversation,
/// date, name and size (private file), plus whether their files are still on disk. Read-only.
/// Launch: `--spike --gone-report`.
public enum GoneReport {
    public static func run(into r: SpikeReport) async {
        r.section("Attachments gone since the last scan")
        guard let data = try? AuditIndexer(store: try IndexStore()).cachedMessages() else { r.add("No index"); return }
        let local = data.attachments.filter(\.isOnDisk)
        guard let present = try? MessagesPresence.present(Set(local.map(\.guid))) else { r.add("Couldn't read chat.db"); return }
        let gone = local.filter { !present.contains($0.guid) }
        let chats = Dictionary(uniqueKeysWithValues: data.conversations.map { ($0.rowID, $0) })
        let stillOnDisk = gone.filter { $0.path.map { FileManager.default.fileExists(atPath: $0) } ?? false }
        r.add("Gone: \(gone.count) attachments, \(SpikeReport.gb(gone.reduce(0) { $0 + $1.bytes })); files still on disk: \(stillOnDisk.count)")
        var lines = ["name\tsize\tmessageDate\tfromMe\tchat\tparticipants"]
        for a in gone.sorted(by: { $0.bytes > $1.bytes }) {
            let c = a.chatRowID.flatMap { chats[$0] }
            lines.append("\(URL(fileURLWithPath: a.path ?? "").lastPathComponent)\t\(MessagesCleanupList.size(a))\t\(a.date.map { ISO8601DateFormatter().string(from: $0) } ?? "")\t\(a.isFromMe)\t\(c?.displayName ?? "")\t\(c?.participants.joined(separator: ",") ?? "")")
        }
        let file = ReclaimPaths.caches.appending(path: "spikes/gone.tsv")
        try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        r.add("List (private): \(file.path)")
    }
}
