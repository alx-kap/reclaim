import Foundation

/// Clean Up Messages (M2): mirrors System Settings → General → Storage → Messages ⓘ, which
/// lists the largest attachments on this Mac by size with name and size. Each row says
/// whether it's safe to delete there (already in the Photos library) or should be kept.
/// Reclaim deletes nothing; the user deletes in System Settings (docs/research/messages-photos.md).
public enum MessagesCleanupList {
    public enum Status: Sendable, Equatable {
        /// Already in the Photos library (every attachment with this name and size is).
        case safe
        /// Only in Messages: deleting it loses it.
        case keep
        /// Same name and size as another attachment with a different status: the two rows
        /// can't be told apart in System Settings, so keep both.
        case unsure
    }

    public struct Row: Sendable, Identifiable, Equatable {
        public var attachment: AttachmentRecord
        public var name: String
        /// As System Settings shows it ("612 MB").
        public var size: String
        public var status: Status
        public var id: String { attachment.guid }
    }

    /// The `limit` largest attachments still in Messages, largest first, as System Settings lists
    /// them (it shows the 400 largest). `gone` holds guids deleted since the last scan.
    public static func rows(attachments: [AttachmentRecord], inPhotos: Set<Int64>, gone: Set<String> = [],
                            limit: Int = 400) -> [Row] {
        let local = attachments.filter { $0.isOnDisk && $0.path != nil && !gone.contains($0.guid) }
        func key(_ a: AttachmentRecord) -> String { name(a) + "|" + size(a) }
        var safeByKey: [String: Bool] = [:]
        for a in local {
            let s = inPhotos.contains(a.rowID)
            safeByKey[key(a)] = (safeByKey[key(a)] ?? s) && s
        }
        var anySafe: Set<String> = []
        for a in local where inPhotos.contains(a.rowID) { anySafe.insert(key(a)) }
        return local
            .sorted { (bytes($0), $0.rowID) > (bytes($1), $1.rowID) }
            .prefix(limit)
            .map { a in
                let k = key(a)
                let status: Status = safeByKey[k] == true ? .safe : anySafe.contains(k) ? .unsure : .keep
                return Row(attachment: a, name: name(a), size: size(a), status: status)
            }
    }

    /// Totals over every attachment on this Mac (not just the listed ones).
    public static func safeTotals(attachments: [AttachmentRecord], inPhotos: Set<Int64>, gone: Set<String> = [],
                                  kind: AttachmentRecord.Kind? = nil) -> (count: Int, bytes: Int64) {
        attachments.reduce((0, Int64(0))) { acc, a in
            guard a.isOnDisk, !gone.contains(a.guid), inPhotos.contains(a.rowID), kind == nil || a.kind == kind else { return acc }
            return (acc.0 + 1, acc.1 + a.bytes)
        }
    }

    static func bytes(_ a: AttachmentRecord) -> Int64 { a.fileBytes ?? a.bytes }
    static func name(_ a: AttachmentRecord) -> String {
        // Demo attachments point at stock photos; show their made-up file names instead.
        if DemoLibrary.isActive, let name = a.transferName { return name }
        return URL(fileURLWithPath: a.path ?? "").lastPathComponent
    }

    /// System Settings uses file-style decimal sizes.
    public static func size(_ a: AttachmentRecord) -> String {
        let f = ByteCountFormatter(); f.countStyle = .file
        return f.string(fromByteCount: bytes(a))
    }
}
