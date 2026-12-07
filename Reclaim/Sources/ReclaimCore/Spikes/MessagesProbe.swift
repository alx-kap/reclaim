import Contacts
import Foundation

/// Spikes S2–S4: Messages access check, chat.db schema and attachment sizes, Contacts lookup.
public enum MessagesProbe {
    static let expectedColumns: [String: [String]] = [
        "attachment": ["ROWID", "guid", "created_date", "filename", "uti", "mime_type", "transfer_state",
                       "is_outgoing", "transfer_name", "total_bytes", "is_sticker", "hide_attachment"],
        "message": ["ROWID", "guid", "handle_id", "is_from_me", "date", "cache_has_attachments"],
        "chat": ["ROWID", "guid", "chat_identifier", "display_name", "style"],
        "handle": ["ROWID", "id"],
        "message_attachment_join": ["message_id", "attachment_id"],
        "chat_message_join": ["chat_id", "message_id"],
        "chat_handle_join": ["chat_id", "handle_id"],
    ]

    public static func run(into r: SpikeReport, contacts: ContactNameResolver?) {
        r.section("S3 — Messages access")
        let access = MessagesAccess.check()
        r.add("Status: \(access)")
        guard access == .granted else { return }

        r.section("S2 — chat.db")
        let clock = ContinuousClock()
        let t0 = clock.now
        let snapshot: ChatDBSnapshot
        do { snapshot = try ChatDBSnapshot.make() } catch { r.add("Snapshot failed: \(error)"); return }
        defer { snapshot.remove() }
        r.add("Snapshot copy: \(SpikeReport.secs(clock.now - t0))")
        for suffix in ["", "-wal", "-shm"] {
            let p = snapshot.databaseURL.path + suffix
            let size = (try? FileManager.default.attributesOfItem(atPath: p)[.size] as? Int64) ?? nil
            r.add("  chat.db\(suffix): \(size.map(SpikeReport.gb) ?? "absent")")
        }
        let db: SQLiteDatabase
        do { db = try snapshot.open() } catch { r.add("Open failed: \(error)"); return }

        do {
            for (table, expected) in expectedColumns.sorted(by: { $0.key < $1.key }) {
                let cols = try db.columns(of: table)
                let missing = expected.filter { !cols.contains($0) }
                r.add("\(table): \(cols.count) columns; missing expected: \(missing.isEmpty ? "none" : missing.joined(separator: ", "))")
            }
            func scalar(_ sql: String) throws -> Int64 {
                var v: Int64 = 0
                try db.query(sql) { v = $0.int(0) }
                return v
            }
            r.add("")
            r.add("Messages: \(try scalar("SELECT COUNT(*) FROM message")), chats: \(try scalar("SELECT COUNT(*) FROM chat")), handles: \(try scalar("SELECT COUNT(*) FROM handle"))")
            let attCount = try scalar("SELECT COUNT(*) FROM attachment")
            let attBytes = try scalar("SELECT COALESCE(SUM(total_bytes),0) FROM attachment")
            r.add("Attachments: \(attCount), SUM(total_bytes) = \(SpikeReport.gb(attBytes))")
            r.add("total_bytes NULL: \(try scalar("SELECT COUNT(*) FROM attachment WHERE total_bytes IS NULL")), = 0: \(try scalar("SELECT COUNT(*) FROM attachment WHERE total_bytes = 0"))")
            r.add("Attachments not joined to any message: \(try scalar("SELECT COUNT(*) FROM attachment WHERE ROWID NOT IN (SELECT attachment_id FROM message_attachment_join)"))")
            r.add("Attachment→chat rows via main joins: \(try scalar("SELECT COUNT(*) FROM attachment a JOIN message_attachment_join maj ON maj.attachment_id = a.ROWID JOIN chat_message_join cmj ON cmj.message_id = maj.message_id"))")

            r.add("")
            r.add("By transfer_state:")
            try db.query("SELECT transfer_state, COUNT(*), COALESCE(SUM(total_bytes),0) FROM attachment GROUP BY transfer_state ORDER BY 3 DESC") {
                r.add("  \($0.optionalInt(0).map(String.init) ?? "NULL"): \($0.int(1)) items, \(SpikeReport.gb($0.int(2)))")
            }
            r.add("Stickers: \(try scalar("SELECT COUNT(*) FROM attachment WHERE is_sticker = 1")) items, \(SpikeReport.gb(try scalar("SELECT COALESCE(SUM(total_bytes),0) FROM attachment WHERE is_sticker = 1")))")
            r.add("hide_attachment=1: \(try scalar("SELECT COUNT(*) FROM attachment WHERE hide_attachment = 1")) items, \(SpikeReport.gb(try scalar("SELECT COALESCE(SUM(total_bytes),0) FROM attachment WHERE hide_attachment = 1")))")
            r.add("By MIME top-level type:")
            try db.query("""
                SELECT COALESCE(substr(mime_type, 1, instr(mime_type, '/') - 1), '(none)'), COUNT(*), COALESCE(SUM(total_bytes),0)
                FROM attachment GROUP BY 1 ORDER BY 3 DESC
                """) { r.add("  \($0.string(0) ?? "?"): \($0.int(1)) items, \(SpikeReport.gb($0.int(2)))") }

            // On-disk check: does every attachment's file exist, and what about total_bytes when it doesn't?
            var onDisk = Tally(), notOnDisk = Tally(), noFilename = Tally()
            var onDiskActual: Int64 = 0, sizeMismatch = 0
            var notOnDiskWithBytes = 0
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let t1 = clock.now
            var crossTab: [Int64: [Tally]] = [:]
            var referenced = Set<String>()
            try db.query("SELECT filename, COALESCE(total_bytes,0), COALESCE(transfer_state,-99) FROM attachment") { row in
                let bytes = row.int(1)
                let state = row.int(2)
                if crossTab[state] == nil { crossTab[state] = [Tally(), Tally(), Tally()] }
                guard var path = row.string(0), !path.isEmpty else {
                    noFilename.add(bytes); crossTab[state]![2].add(bytes); return
                }
                if path.hasPrefix("~") { path = home + path.dropFirst() }
                var st = stat()
                referenced.insert(path)
                if lstat(path, &st) == 0 {
                    crossTab[state]![0].add(bytes)
                    onDisk.add(bytes)
                    onDiskActual += Int64(st.st_size)
                    if Int64(st.st_size) != bytes { sizeMismatch += 1 }
                } else {
                    crossTab[state]![1].add(bytes)
                    notOnDisk.add(bytes)
                    if bytes > 0 { notOnDiskWithBytes += 1 }
                }
            }
            r.add("")
            r.add("File exists on this Mac: \(onDisk.text) (actual file sizes \(SpikeReport.gb(onDiskActual)); size ≠ total_bytes for \(sizeMismatch))")
            r.add("File missing: \(notOnDisk.text); of which total_bytes > 0: \(notOnDiskWithBytes)")
            r.add("No filename: \(noFilename.text)")
            r.add("transfer_state × file status (exists / missing / no filename):")
            for (state, t) in crossTab.sorted(by: { $0.key < $1.key }) {
                r.add("  \(state): \(t[0].text) / \(t[1].text) / \(t[2].text)")
            }
            r.add("(none)-MIME attachments by UTI (top 5):")
            try db.query("SELECT COALESCE(uti,'NULL'), COUNT(*), COALESCE(SUM(total_bytes),0) FROM attachment WHERE mime_type IS NULL GROUP BY 1 ORDER BY 3 DESC LIMIT 5") {
                r.add("  \($0.string(0) ?? "?"): \($0.int(1)) items, \(SpikeReport.gb($0.int(2)))")
            }
            r.add("On-disk check time: \(SpikeReport.secs(clock.now - t1))")

            let t2 = clock.now
            let (files, alloc, unref) = directorySize(FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Messages/Attachments"), referenced: referenced)
            r.add("~/Library/Messages/Attachments: \(files) files, \(SpikeReport.gb(alloc)) allocated (\(SpikeReport.secs(clock.now - t2)))")
            r.add("Files not referenced by any attachment row, by extension (top 8):")
            for (ext, t) in unref.sorted(by: { $0.value.bytes > $1.value.bytes }).prefix(10) { r.add("  .\(ext): \(t.text)") }

            r.add("")
            r.add("By year (attachment created_date):")
            var byYear: [Int: Tally] = [:]
            let cal = Calendar(identifier: .gregorian)
            try db.query("SELECT created_date, COALESCE(total_bytes,0) FROM attachment") { row in
                let y = AppleDate.date(fromChatDB: row.int(0)).map { cal.component(.year, from: $0) } ?? 0
                byYear[y, default: Tally()].add(row.int(1))
            }
            for (y, t) in byYear.sorted(by: { $0.key < $1.key }) { r.add("  \(y == 0 ? "no date" : String(y)): \(t.text)") }

            r.add("")
            r.add("Top 10 conversations by bytes (no names):")
            try db.query("""
                SELECT c.style, COUNT(*), COALESCE(SUM(a.total_bytes),0)
                FROM attachment a
                JOIN message_attachment_join maj ON maj.attachment_id = a.ROWID
                JOIN chat_message_join cmj ON cmj.message_id = maj.message_id
                JOIN chat c ON c.ROWID = cmj.chat_id
                GROUP BY c.ROWID ORDER BY 3 DESC LIMIT 10
                """) { r.add("  \($0.int(0) == 43 ? "group" : "1:1"): \($0.int(1)) items, \(SpikeReport.gb($0.int(2)))") }

            r.section("S4 — Contacts")
            r.add("Authorization: \(ContactNameResolver.authorizationStatus.rawValue) (3 = authorized, 4 = limited)")
            if let contacts {
                r.add("Contacts loaded: \(contacts.contactCount)")
                var handles = 0, resolved = 0, phones = 0, phonesResolved = 0, emails = 0, emailsResolved = 0
                var bytesTotal: Int64 = 0, bytesResolved: Int64 = 0
                try db.query("""
                    SELECT h.id, COALESCE(SUM(a.total_bytes),0) FROM handle h
                    LEFT JOIN message m ON m.handle_id = h.ROWID
                    LEFT JOIN message_attachment_join maj ON maj.message_id = m.ROWID
                    LEFT JOIN attachment a ON a.ROWID = maj.attachment_id
                    GROUP BY h.ROWID
                    """) { row in
                    let id = row.string(0) ?? ""
                    let hit = contacts.name(for: id) != nil
                    handles += 1; bytesTotal += row.int(1)
                    if hit { resolved += 1; bytesResolved += row.int(1) }
                    if id.contains("@") { emails += 1; if hit { emailsResolved += 1 } }
                    else { phones += 1; if hit { phonesResolved += 1 } }
                }
                r.add("Handles resolved: \(resolved)/\(handles) (phones \(phonesResolved)/\(phones), emails \(emailsResolved)/\(emails))")
                r.add("Attachment bytes from resolved handles: \(SpikeReport.gb(bytesResolved)) of \(SpikeReport.gb(bytesTotal))")
            } else {
                r.add("Contacts not available.")
            }
        } catch {
            r.add("Query failed: \(error)")
        }
    }

    static func directorySize(_ url: URL, referenced: Set<String>) -> (Int, Int64, [String: Tally]) {
        var unref: [String: Tally] = [:]
        let referencedDirs = Set(referenced.map { ($0 as NSString).deletingLastPathComponent })
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) else { return (0, 0, [:]) }
        var files = 0
        var bytes: Int64 = 0
        for case let f as URL in e {
            guard let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true else { continue }
            files += 1
            let b = Int64(v.totalFileAllocatedSize ?? 0)
            bytes += b
            if !referenced.contains(f.path) {
                let ext = f.pathExtension.lowercased()
                unref[ext, default: Tally()].add(b)
                // Is there a referenced file in the same folder (e.g. Live Photo .mov next to its .heic)?
                let dir = f.deletingLastPathComponent().path
                if referencedDirs.contains(dir) { unref[ext + " (next to a referenced file)", default: Tally()].add(b) }
            }
        }
        return (files, bytes, unref)
    }
}
