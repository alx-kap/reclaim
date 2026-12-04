import Foundation

/// M2 check: what chat.db holds now for attachments that vanished after deleting them in
/// System Settings → Storage → Messages. Looks them up by file name and size in a fresh snapshot
/// (new rows?) and counts rows by transfer_state / filename presence. Also lists the tables that
/// look like Messages' Recently Deleted. Read-only. Launch: `--spike --gone-detail`.
public enum GoneDetail {
    public static func run(into r: SpikeReport) async {
        r.section("What chat.db holds for the attachments deleted in System Settings")
        let file = ReclaimPaths.caches.appending(path: "spikes/gone.tsv")
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { r.add("Run --gone-report first"); return }
        let names = text.split(separator: "\n").dropFirst().compactMap { $0.split(separator: "\t").first.map(String.init) }
        do {
            let snap = try ChatDBSnapshot.make()
            defer { snap.remove() }
            let db = try snap.open()
            var tables: [String] = []
            try db.query("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name") { if let n = $0.string(0) { tables.append(n) } }
            r.add("Tables that look like Recently Deleted: \(tables.filter { $0.contains("recoverable") || $0.contains("deleted") }.joined(separator: ", "))")
            r.add("attachment columns: \(try db.columns(of: "attachment").joined(separator: ", "))")
            var found = 0, withFile = 0, states: [Int64: Int] = [:]
            var sample: [String] = []
            for n in Set(names) {
                try db.query("SELECT guid, filename, transfer_state, total_bytes FROM attachment WHERE transfer_name = ? OR filename LIKE ?",
                             [.text(n), .text("%/" + n)]) { row in
                    found += 1
                    if row.string(1) != nil { withFile += 1 }
                    states[row.int(2), default: 0] += 1
                    if sample.count < 3 { sample.append("filename \(row.string(1) == nil ? "NULL" : "set"), state \(row.int(2)), bytes \(row.int(3))") }
                }
            }
            r.add("Rows now with those names: \(found) (filename set: \(withFile)); transfer_state counts: \(states.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))")
            r.add("Samples: \(sample.joined(separator: " | "))")
            // Are the gone guids queued as sync deletions?
            if let idx = try? AuditIndexer(store: try IndexStore()).cachedMessages() {
                let goneGuids = Set(idx.attachments.filter(\.isOnDisk).map(\.guid))
                for t in ["sync_deleted_attachments", "sync_deleted_messages"] {
                    let cols = try db.columns(of: t)
                    var total = 0, hits = 0
                    try db.query("SELECT * FROM \(t)") { row in
                        total += 1
                        for i in 0..<Int32(cols.count) { if let v = row.string(i), goneGuids.contains(v) { hits += 1; break } }
                    }
                    r.add("\(t): columns \(cols.joined(separator: ", ")); rows \(total); rows naming an attachment from the last scan: \(hits)")
                }
                var ckStates: [Int64: Int] = [:]
                try db.query("SELECT ck_sync_state FROM attachment") { ckStates[$0.int(0), default: 0] += 1 }
                r.add("attachment.ck_sync_state counts: \(ckStates.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "))")
            }
        } catch { r.add("Failed: \(error)") }
    }
}
