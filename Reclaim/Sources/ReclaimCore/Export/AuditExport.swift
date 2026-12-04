import Foundation

/// Writes the audit as Markdown (shareable: totals only, no names, handles or file names)
/// and CSV files (for the user's own use; conversations.csv contains names).
public enum AuditExport {
    public struct Input: Sendable {
        public var assets: [AssetRecord]
        public var photos: PhotosBreakdown?
        public var messages: MessagesBreakdown?
        public var levers: [Lever]
        /// Apple's figures in GB, keyed "Photos", "Messages", "Backups", "Everything else", "Plan".
        public var appleFiguresGB: [(String, Double)]
        public var date: Date

        public init(assets: [AssetRecord], photos: PhotosBreakdown?, messages: MessagesBreakdown?,
                    levers: [Lever], appleFiguresGB: [(String, Double)], date: Date = Date()) {
            self.assets = assets
            self.photos = photos
            self.messages = messages
            self.levers = levers
            self.appleFiguresGB = appleFiguresGB
            self.date = date
        }
    }

    /// Writes summary.md, levers.csv, photos.csv and conversations.csv into a new folder
    /// "Reclaim audit YYYY-MM-DD" inside `parent`. Returns the folder.
    @discardableResult
    public static func write(_ input: Input, to parent: URL, conversationTitle: (ConversationRecord) -> String) throws -> URL {
        let day = input.date.formatted(.iso8601.year().month().day())
        var folder = parent.appending(path: "Reclaim audit \(day)")
        var n = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = parent.appending(path: "Reclaim audit \(day) (\(n))")
            n += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try markdown(input).write(to: folder.appending(path: "summary.md"), atomically: true, encoding: .utf8)
        try leversCSV(input.levers).write(to: folder.appending(path: "levers.csv"), atomically: true, encoding: .utf8)
        try assetsCSV(input.assets).write(to: folder.appending(path: "photos.csv"), atomically: true, encoding: .utf8)
        if let m = input.messages {
            try conversationsCSV(m.conversations, title: conversationTitle)
                .write(to: folder.appending(path: "conversations.csv"), atomically: true, encoding: .utf8)
        }
        return folder
    }

    // MARK: Markdown

    public static func markdown(_ input: Input) -> String {
        let b = ByteFormat.string
        var md: [String] = []
        md.append("# Reclaim storage audit — \(input.date.formatted(.iso8601.year().month().day()))")
        md.append("")
        md.append("Read-only audit. Sizes in decimal units, like Apple's. No names or file names in this file.")
        md.append("")
        md.append("## Totals")
        md.append("")
        md.append("| | Apple says | Reclaim measured |")
        md.append("|---|---:|---:|")
        let apple = Dictionary(input.appleFiguresGB, uniquingKeysWith: { a, _ in a })
        func gbText(_ v: Double?) -> String { v.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) GB" } ?? "—" }
        md.append("| Photos | \(gbText(apple["Photos"])) | \(input.photos.map { b($0.total.bytes) } ?? "—") |")
        md.append("| Messages | \(gbText(apple["Messages"])) | \(input.messages.map { b($0.total.bytes) } ?? "—") |")
        for key in ["Backups", "Everything else", "Plan"] where apple[key] != nil {
            md.append("| \(key) | \(gbText(apple[key])) | — |")
        }
        if let p = input.photos {
            md.append("")
            md.append("Photos: \(p.total.count.formatted()) items; \(b(p.total.bytes - p.localBytes)) only in iCloud. Shared Albums (not counted above): \(p.sharedAlbums.count.formatted()) items, \(b(p.sharedAlbums.bytes)).")
        }
        if let m = input.messages {
            md.append("Messages: \(m.total.count.formatted()) attachments; \(b(m.total.bytes - m.onThisMac.bytes)) not downloaded to this Mac; \(m.conversations.count.formatted()) conversations with attachments.")
        }

        md.append("")
        md.append("## Where space could come back")
        md.append("")
        md.append("Estimates overlap; don't add them up.")
        md.append("")
        md.append("| Lever | Estimate | Items | Kind | Milestone |")
        md.append("|---|---:|---:|---|---|")
        for l in input.levers where l.estimatedBytes > 0 {
            md.append("| \(l.title) | ~\(b(l.estimatedBytes)) | \(l.candidateCount.formatted()) | \(l.kind == .nonDestructive ? "keeps items" : "deletion, user chooses") | \(l.milestone) |")
        }

        if let p = input.photos {
            md.append("")
            md.append("## Photos by type")
            md.append("")
            md.append("| Type | Items | Size |")
            md.append("|---|---:|---:|")
            for (c, t) in p.byCategory.sorted(by: { $0.value.bytes > $1.value.bytes }) {
                md.append("| \(c.rawValue) | \(t.count.formatted()) | \(b(t.bytes)) |")
            }
            md.append("")
            md.append("## Photos by year")
            md.append("")
            md.append("| Year | Items | Size |")
            md.append("|---|---:|---:|")
            for (y, t) in p.byYear.sorted(by: { $0.key < $1.key }) {
                md.append("| \(y == 0 ? "no date" : String(y)) | \(t.count.formatted()) | \(b(t.bytes)) |")
            }
        }
        if let m = input.messages {
            md.append("")
            md.append("## Messages attachments by type")
            md.append("")
            md.append("| Type | Items | Size |")
            md.append("|---|---:|---:|")
            for (k, t) in m.byKind.sorted(by: { $0.value.bytes > $1.value.bytes }) {
                md.append("| \(k.displayName) | \(t.count.formatted()) | \(b(t.bytes)) |")
            }
            md.append("")
            md.append("## Messages attachments by year")
            md.append("")
            md.append("| Year | Items | Size |")
            md.append("|---|---:|---:|")
            for (y, t) in m.byYear.sorted(by: { $0.key < $1.key }) {
                md.append("| \(y == 0 ? "no date" : String(y)) | \(t.count.formatted()) | \(b(t.bytes)) |")
            }
            md.append("")
            md.append("Largest conversations (no names): " + m.conversations.prefix(10).map { b($0.totals.bytes) }.joined(separator: ", "))
        }
        md.append("")
        return md.joined(separator: "\n")
    }

    // MARK: CSV

    /// RFC 4180 field: quoted when it contains a comma, quote, CR or LF; quotes doubled.
    public static func csvField(_ s: String) -> String {
        guard s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else { return s }
        return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    static func csv(_ header: [String], _ rows: [[String]]) -> String {
        ([header] + rows).map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    static func iso(_ d: Date?) -> String { d.map { $0.formatted(.iso8601) } ?? "" }

    public static func leversCSV(_ levers: [Lever]) -> String {
        csv(["lever", "title", "kind", "milestone", "estimated_bytes", "candidate_count", "candidate_bytes", "formula"],
            levers.map { [$0.id.rawValue, $0.title, $0.kind.rawValue, $0.milestone, String($0.estimatedBytes),
                          String($0.candidateCount), String($0.candidateBytes), $0.formula] })
    }

    /// One row per asset of the own library and Shared Albums. No file names.
    public static func assetsCSV(_ assets: [AssetRecord]) -> String {
        csv(["local_identifier", "source", "category", "created", "width", "height", "duration_s", "bytes",
             "bytes_on_this_mac", "unknown_size_files", "favorite", "hidden", "edited", "albums", "primary_uti"],
            assets.map { a in
                [a.localIdentifier, a.source.rawValue, PhotosBreakdown.category(of: a).rawValue, iso(a.creationDate),
                 String(a.pixelWidth), String(a.pixelHeight), String(format: "%.2f", a.duration), String(a.knownBytes),
                 String(a.localBytes), String(a.unknownSizeCount), a.isFavorite ? "1" : "0", a.isHidden ? "1" : "0",
                 a.hasAdjustments ? "1" : "0", String(a.userAlbumCount), a.primaryUTI ?? ""]
            })
    }

    /// One row per conversation with attachments. Contains names: for the user's own use.
    public static func conversationsCSV(_ conversations: [ConversationRecord], title: (ConversationRecord) -> String) -> String {
        csv(["conversation", "group", "participants", "attachments", "bytes", "video_bytes", "photo_bytes",
             "bytes_on_this_mac", "bytes_sent_by_me", "first", "last"],
            conversations.map { c in
                let t = c.totals
                return [title(c), c.isGroup ? "1" : "0", String(c.participants.count), String(t.count), String(t.bytes),
                        String(t.bytesByKind[.video] ?? 0), String(t.bytesByKind[.image] ?? 0), String(t.bytesOnDisk),
                        String(t.bytesFromMe), iso(t.firstDate), iso(t.lastDate)]
            })
    }
}
