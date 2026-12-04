import Foundation

/// M2 research spike: are Photos items that match *received* Messages photos real library
/// items or "Shared with You" (syndicated) views? Reads a COPY of Photos.sqlite (never the live
/// file) and reports, per group, the values of syndication/import-related columns. Aggregates
/// only. Launch: `--spike --photos-db-probe`. Needs Full Disk Access.
public enum PhotosDBProbe {
    public static func run(into r: SpikeReport) async {
        r.section("Photos database probe (read-only copy)")
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        for dir in ["Library/Photos/Libraries", "Library/Photos"] {
            let items = (try? fm.contentsOfDirectory(atPath: home.appending(path: dir).path)) ?? []
            r.add("~/\(dir): \(items.isEmpty ? "(none or not readable)" : items.joined(separator: ", "))")
        }
        let synd = home.appending(path: "Library/Photos/Libraries/Syndication.photoslibrary")
        if fm.fileExists(atPath: synd.path) {
            let size = (fm.enumerator(at: synd, includingPropertiesForKeys: [.totalFileAllocatedSizeKey])?.allObjects as? [URL] ?? [])
                .reduce(Int64(0)) { $0 + Int64((try? $1.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
            r.add("Syndication.photoslibrary on disk: \(SpikeReport.gb(size))")
        }
        let live = home.appending(path: "Pictures/Photos Library.photoslibrary/database/Photos.sqlite")
        let work = ReclaimPaths.work.appending(path: "photosdb-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            for s in ["", "-wal", "-shm"] where fm.fileExists(atPath: live.path + s) {
                try fm.copyItem(atPath: live.path + s, toPath: work.appending(path: "Photos.sqlite" + s).path)
            }
            let db = try SQLiteDatabase(path: work.appending(path: "Photos.sqlite").path, readOnly: true)
            let cols = try db.columns(of: "ZASSET")
            let interesting = cols.filter { c in ["SYNDICATION", "SAVEDASSET", "IMPORTED", "SAVED", "SOURCE"].contains { c.uppercased().contains($0) } }
            r.add("ZASSET columns of interest: \(interesting.joined(separator: ", "))")
            // Groups of matched assets.
            let indexer = AuditIndexer(store: try IndexStore())
            let photos = try indexer.cachedPhotos().assets
            let atts = try indexer.cachedMessages().attachments.filter { $0.kind == .image || $0.kind == .video }
            let matches = try await PhotosMatcher(store: try MatchStore()).run(attachments: atts, assets: photos)
            let byRow = Dictionary(uniqueKeysWithValues: atts.map { ($0.rowID, $0) })
            let received = Set(matches.filter { byRow[$0.attachmentRowID]?.isFromMe == false }.map { uuid($0.assetID) })
            let sent = Set(matches.filter { byRow[$0.attachmentRowID]?.isFromMe == true }.map { uuid($0.assetID) })
            let all = Set(photos.filter { $0.source == .userLibrary }.map { uuid($0.localIdentifier) })
            for col in interesting {
                var counts: [String: [String: Int]] = [:]   // group → value → count
                try db.query("SELECT ZUUID, \(col) FROM ZASSET") { row in
                    guard let u = row.string(0) else { return }
                    let v = row.isNull(1) ? "NULL" : (row.string(1) ?? "?")
                    if received.contains(u) { counts["received-match", default: [:]][v, default: 0] += 1 }
                    if sent.contains(u) { counts["sent-match", default: [:]][v, default: 0] += 1 }
                    if all.contains(u) { counts["library", default: [:]][v, default: 0] += 1 }
                    else { counts["not-in-PhotoKit", default: [:]][v, default: 0] += 1 }
                }
                r.add("\(col):")
                for g in ["library", "sent-match", "received-match", "not-in-PhotoKit"] {
                    let vs = (counts[g] ?? [:]).sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)=\($0.value)" }
                    r.add("  \(g): \(vs.joined(separator: ", "))")
                }
            }
            var total = 0
            try db.query("SELECT COUNT(*) FROM ZASSET") { total = Int($0.int(0)) }
            r.add("ZASSET rows: \(total); PhotoKit user-library items: \(all.count); received matches: \(received.count); sent matches: \(sent.count)")
        } catch {
            r.add("Probe failed: \(error)")
        }
    }

    /// PhotoKit localIdentifier "UUID/L0/001" → ZUUID.
    static func uuid(_ id: String) -> String { String(id.split(separator: "/").first ?? "") }
}
