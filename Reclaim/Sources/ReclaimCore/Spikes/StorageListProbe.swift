import AppKit
import ApplicationServices
import Foundation

/// M2 research spike, read-only: System Settings → General → Storage → Messages ⓘ.
/// Opens the list through Accessibility, reads every row (name, date, size), compares with
/// chat.db, checks whether the table's selection can be set, then closes the sheet with Done.
/// Never presses Delete and never selects anything. Needs the Accessibility permission.
/// Launch: `--spike --storage-list-probe`.
public enum StorageListProbe {
    public static func run(into r: SpikeReport) async {
        r.section("System Settings Messages list probe (read-only)")
        let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        r.add("Accessibility trusted: \(trusted)")
        guard trusted else { r.add("Grant Reclaim Accessibility in System Settings → Privacy & Security, then run again."); return }

        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
        guard let app = await waitFor(seconds: 15, { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first }) else {
            r.add("System Settings didn't start"); return
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        // The Messages row's "Show Detail" button appears once sizes are calculated.
        guard let button = await waitFor(seconds: 120, { messagesDetailButton(root) }) else {
            r.add("Couldn't find the Messages row's detail button (still calculating?)"); return
        }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
        guard let table = await waitFor(seconds: 30, { sheetTable(root) }) else {
            r.add("Sheet with the table didn't appear"); return
        }
        // Let the list fill.
        var rows: [AXUIElement] = []
        var last = -1
        for _ in 0..<30 {
            rows = (attr(table, kAXRowsAttribute) as? [AXUIElement]) ?? []
            if rows.count == last && rows.count > 0 { break }
            last = rows.count
            try? await Task.sleep(for: .seconds(1))
        }
        var settable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(table, kAXSelectedRowsAttribute as CFString, &settable)
        r.add("Rows: \(rows.count); selection settable (AXSelectedRows): \(settable.boolValue)")
        let multi = (attr(table, "AXAllowsMultipleSelection" as String) as? Bool).map(String.init) ?? "not exposed"
        r.add("Multiple selection attribute: \(multi)")

        let clock = ContinuousClock(), t0 = clock.now
        var entries: [(name: String, date: String, size: String)] = []
        for row in rows {
            let texts = staticTexts(row)
            entries.append((texts[safe: 0] ?? "", texts[safe: 1] ?? "", texts[safe: 2] ?? ""))
        }
        r.add("Read \(entries.count) rows in \(clock.now - t0); empty names: \(entries.filter { $0.name.isEmpty }.count); sample columns: \(entries.first.map { "name \($0.name.count) chars, date '\(shape($0.date))', size '\(shape($0.size))'" } ?? "—")")

        // Compare with chat.db (via the index).
        if let atts = try? AuditIndexer(store: try IndexStore()).cachedMessages().attachments {
            let onDisk = atts.filter { $0.isOnDisk && $0.path != nil }
            var byKey: [String: Int] = [:]
            for a in onDisk { byKey[key(name: URL(fileURLWithPath: a.path!).lastPathComponent, bytes: a.fileBytes ?? a.bytes), default: 0] += 1 }
            var matched = 0, ambiguous = 0, unmatched = 0
            var sizeOnly = 0
            for e in entries {
                let k = e.name + "|" + e.size
                switch byKey[k] ?? 0 {
                case 0: unmatched += 1
                case 1: matched += 1
                default: ambiguous += 1
                }
                if byKey[k] == nil, byKey.keys.contains(where: { $0.hasSuffix("|" + e.size) }) { sizeOnly += 1 }
            }
            let listBytes = entries.reduce(0.0) { $0 + parse($1.size) }
            r.add("chat.db attachments on this Mac: \(onDisk.count) (\(SpikeReport.gb(onDisk.reduce(0) { $0 + ($1.fileBytes ?? 0) })) files); list total ≈ \(SpikeReport.gb(Int64(listBytes)))")
            r.add("Rows matched by name + displayed size: unique \(matched), ambiguous \(ambiguous), unmatched \(unmatched) (of which a same-size file exists under another name: \(sizeOnly))")
            let videos = onDisk.filter { $0.kind == .video }
            let videoKeys = Set(videos.map { key(name: URL(fileURLWithPath: $0.path!).lastPathComponent, bytes: $0.fileBytes ?? $0.bytes) })
            r.add("Videos on this Mac: \(videos.count); found in the list: \(entries.filter { videoKeys.contains($0.name + "|" + $0.size) }.count)")
        }
        // Private list of safe test candidates: rows that map to exactly one attachment that is an
        // identical file already in Photos. Written to the caches folder, not the report.
        if let idx = try? AuditIndexer(store: try IndexStore()),
           let atts = try? idx.cachedMessages(), let photos = try? idx.cachedPhotos().assets,
           let matches = try? await PhotosMatcher(store: try MatchStore()).run(attachments: atts.attachments, assets: photos) {
            let identical = Dictionary(uniqueKeysWithValues: matches.filter { $0.method == .identicalFile }.map { ($0.attachmentRowID, $0) })
            var byKey: [String: [AttachmentRecord]] = [:]
            for a in atts.attachments where a.isOnDisk && a.path != nil {
                byKey[key(name: URL(fileURLWithPath: a.path!).lastPathComponent, bytes: a.fileBytes ?? a.bytes), default: []].append(a)
            }
            let chats = Dictionary(uniqueKeysWithValues: atts.conversations.map { ($0.rowID, $0) })
            var lines = ["row\tname\tsize\tlistDate\tkind\tfromMe\tmessageDate\tchat\tguid"]
            var safeRows = 0
            for (i, e) in entries.enumerated() {
                let xs = byKey[e.name + "|" + e.size] ?? []
                guard !xs.isEmpty, xs.allSatisfy({ identical[$0.rowID] != nil }) else { continue }
                safeRows += 1
                if xs.count == 1, let a = xs.first {
                    let chat = a.chatRowID.flatMap { chats[$0] }
                    lines.append("\(i)\t\(e.name)\t\(e.size)\t\(e.date)\t\(a.kind.rawValue)\t\(a.isFromMe)\t\(a.date.map { ISO8601DateFormatter().string(from: $0) } ?? "")\t\(chat?.displayName ?? chat?.identifier ?? "")\t\(a.guid)")
                }
            }
            r.add("Rows whose every matching file is an identical copy already in Photos: \(safeRows) of \(entries.count)")
            let file = ReclaimPaths.caches.appending(path: "spikes/storage-candidates.tsv")
            try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            r.add("Candidates (private): \(file.path)")
        }
        // Close the sheet without changing anything.
        if let done = sheetButton(root, "Done") {
            AXUIElementPerformAction(done, kAXPressAction as CFString)
            r.add("Closed the sheet with Done.")
        }
    }

    /// Opens the list and selects the one row with this name and displayed size, then leaves the
    /// sheet open for the user to review and press Delete… themselves. Never presses Delete.
    /// Launch: `--spike --storage-select <name> <size, e.g. "612 MB">`.
    public static func select(name: String, size: String, into r: SpikeReport) async {
        r.section("Select one row in the Messages list")
        guard AXIsProcessTrusted() else { r.add("Accessibility not granted"); return }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
        guard let app = await waitFor(seconds: 15, { NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences").first }) else { return }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        if sheetTable(root) == nil {
            guard let button = await waitFor(seconds: 120, { messagesDetailButton(root) }) else { r.add("No Messages row"); return }
            AXUIElementPerformAction(button, kAXPressAction as CFString)
        }
        guard let table = await waitFor(seconds: 30, { sheetTable(root) }) else { r.add("No table"); return }
        try? await Task.sleep(for: .seconds(2))
        let rows = (attr(table, kAXRowsAttribute) as? [AXUIElement]) ?? []
        let hits = rows.filter { let t = staticTexts($0); return t[safe: 0] == name && t[safe: 2] == size }
        r.add("Rows: \(rows.count); rows named \(name) at \(size): \(hits.count)")
        guard hits.count == 1, let row = hits.first else { r.add("Not exactly one match: nothing selected."); return }
        let err = AXUIElementSetAttributeValue(table, kAXSelectedRowsAttribute as CFString, [row] as CFArray)
        AXUIElementPerformAction(row, "AXScrollToVisible" as CFString)
        let selected = (attr(table, kAXSelectedRowsAttribute) as? [AXUIElement])?.count ?? -1
        r.add("Set selection: \(err == .success ? "ok" : "error \(err.rawValue)"); selected rows now: \(selected). Sheet left open; Delete is up to the user.")
    }

    // MARK: Helpers

    /// The table inside an open sheet, searching only sheets (fast; no full-tree walk).
    static func sheetTable(_ root: AXUIElement) -> AXUIElement? {
        for w in (attr(root, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            for c in children(w) where role(c) == "AXSheet" {
                if let t = find(c, depth: 0, { role($0) == "AXTable" }) { return t }
            }
        }
        return nil
    }

    static func sheetButton(_ root: AXUIElement, _ name: String) -> AXUIElement? {
        for w in (attr(root, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            for c in children(w) where role(c) == "AXSheet" {
                if let b = find(c, depth: 0, { role($0) == "AXButton" && title($0) == name }) { return b }
            }
        }
        return nil
    }

    static func key(name: String, bytes: Int64) -> String { name + "|" + displayedSize(bytes) }

    /// The size as the Storage list shows it (decimal, one decimal place, e.g. "905.6 MB").
    static func displayedSize(_ bytes: Int64) -> String {
        let f = ByteCountFormatter(); f.countStyle = .file
        return f.string(fromByteCount: bytes)
    }

    static func parse(_ s: String) -> Double {
        let parts = s.replacingOccurrences(of: ",", with: "").split(separator: " ")
        guard parts.count == 2, let v = Double(parts[0]) else { return 0 }
        let m: Double = ["bytes": 1, "KB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12][String(parts[1])] ?? 0
        return v * m
    }

    static func shape(_ s: String) -> String { String(s.map { $0.isNumber ? "9" : $0 }) }

    static func attr(_ e: AXUIElement, _ a: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }
    static func role(_ e: AXUIElement) -> String { attr(e, kAXRoleAttribute) as? String ?? "" }
    static func title(_ e: AXUIElement) -> String { attr(e, kAXTitleAttribute) as? String ?? "" }
    static func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    static func hasAncestorSheet(_ e: AXUIElement) -> Bool {
        var cur: AXUIElement? = e
        for _ in 0..<30 {
            guard let c = cur else { return false }
            if role(c) == "AXSheet" { return true }
            cur = attr(c, kAXParentAttribute).map { $0 as! AXUIElement }
        }
        return false
    }

    static func find(_ e: AXUIElement, depth: Int, _ match: (AXUIElement) -> Bool) -> AXUIElement? {
        if match(e) { return e }
        guard depth < 30 else { return nil }
        for c in children(e) { if let f = find(c, depth: depth + 1, match) { return f } }
        return nil
    }

    static func staticTexts(_ e: AXUIElement) -> [String] {
        var out: [String] = []
        func walk(_ x: AXUIElement, _ d: Int) {
            if role(x) == "AXStaticText", let v = attr(x, kAXValueAttribute) as? String { out.append(v) }
            guard d < 6 else { return }
            for c in children(x) { walk(c, d + 1) }
        }
        walk(e, 0)
        return out
    }

    /// The "Show Detail" button in the row whose text is "Messages".
    static func messagesDetailButton(_ root: AXUIElement) -> AXUIElement? {
        find(root, depth: 0) { g in
            guard role(g) == "AXGroup" else { return false }
            let kids = children(g)
            return kids.contains { role($0) == "AXStaticText" && (attr($0, kAXValueAttribute) as? String) == "Messages" }
                && kids.contains { role($0) == "AXButton" }
        }.flatMap { g in children(g).first { role($0) == "AXButton" } }
    }

    static func waitFor<T>(seconds: Double, _ f: () -> T?) async -> T? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let v = f() { return v }
            try? await Task.sleep(for: .milliseconds(500))
        }
        return nil
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
