import CryptoKit
import Foundation

/// M2 task 4, "Save before deleting": copies a conversation's attachments (as Messages stores
/// them) into a folder, named by date, with file dates set and a manifest CSV. Copies only:
/// nothing under ~/Library/Messages is changed (CLAUDE.md).
public enum AttachmentExporter {
    public struct Item: Sendable {
        public var attachment: AttachmentRecord
        public var conversation: String
        public var sender: String
        public var inPhotos: Bool
        public init(attachment: AttachmentRecord, conversation: String, sender: String, inPhotos: Bool) {
            self.attachment = attachment; self.conversation = conversation; self.sender = sender; self.inPhotos = inPhotos
        }
    }

    public struct Progress: Sendable {
        public var done: Int
        public var total: Int
        public var bytes: Int64
        public init(done: Int, total: Int, bytes: Int64) { self.done = done; self.total = total; self.bytes = bytes }
    }

    public struct Result: Sendable {
        public var folder: URL
        public var exported: Int
        public var bytes: Int64
        /// Not on this Mac, so nothing to copy.
        public var notOnMac: Int
        public var failures: [String]
    }

    public enum ExportError: Error, Equatable { case notEnoughSpace(needed: Int64, available: Int64) }

    /// Exports into a new folder inside `parent` ("Reclaim Export <date>").
    public static func export(_ items: [Item], to parent: URL, now: Date = Date(),
                              progress: @escaping @Sendable (Progress) -> Void = { _ in }) async throws -> Result {
        let fm = FileManager.default
        let local = items.filter { $0.attachment.isOnDisk && $0.attachment.path != nil }
        let needed = local.reduce(Int64(0)) { $0 + ($1.attachment.fileBytes ?? $1.attachment.bytes) + $1.attachment.livePhotoVideoBytes }
        if let free = try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
           free < needed + 100_000_000 {
            throw ExportError.notEnoughSpace(needed: needed, available: free)
        }
        let folder = unique(parent.appending(path: "Reclaim Export \(stamp(now))"))
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)

        var rows = ["conversation,sender,date,file,original_path,bytes,sha256,in_photos"]
        var result = Result(folder: folder, exported: 0, bytes: 0, notOnMac: items.count - local.count, failures: [])
        for (n, item) in local.enumerated() {
            try Task.checkCancellation()
            let a = item.attachment
            let source = URL(fileURLWithPath: a.path!)
            let year = a.date.map { String(Calendar.current.component(.year, from: $0)) } ?? "Undated"
            let dir = folder.appending(path: safe(item.conversation)).appending(path: year)
            do {
                try fm.createDirectory(at: dir, withIntermediateDirectories: true)
                var files = [source]
                if a.kind == .image, a.livePhotoVideoBytes > 0, let mov = livePhotoVideo(next: source) { files.append(mov) }
                for file in files {
                    let name = (a.date.map { stamp($0) + " — " } ?? "") + safe(file.lastPathComponent)
                    let dest = unique(dir.appending(path: name))
                    try fm.copyItem(at: file, to: dest)
                    if let d = a.date { try? fm.setAttributes([.creationDate: d, .modificationDate: d], ofItemAtPath: dest.path) }
                    let size = (try? fm.attributesOfItem(atPath: dest.path)[.size] as? NSNumber)?.int64Value ?? 0
                    let hash = try sha256(dest)
                    rows.append([item.conversation, item.sender, a.date.map { ISO8601DateFormatter().string(from: $0) } ?? "",
                                 String(dest.path.dropFirst(folder.path.count + 1)), file.path, String(size), hash,
                                 item.inPhotos ? "yes" : "no"].map(csv).joined(separator: ","))
                    result.bytes += size
                }
                result.exported += 1
            } catch {
                result.failures.append("\(source.lastPathComponent): \(error.localizedDescription)")
            }
            progress(Progress(done: n + 1, total: local.count, bytes: result.bytes))
        }
        try (rows.joined(separator: "\n") + "\n").write(to: folder.appending(path: "manifest.csv"), atomically: true, encoding: .utf8)
        return result
    }

    /// The Live Photo video Messages keeps next to an image (no row of its own): the largest .mov.
    static func livePhotoVideo(next image: URL) -> URL? {
        let dir = image.deletingLastPathComponent()
        let movs = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey]))?
            .filter { $0.pathExtension.lowercased() == "mov" } ?? []
        return movs.max { ((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) < ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }

    static func sha256(_ url: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: url)
        defer { try? h.close() }
        var hasher = SHA256()
        while let chunk = try h.read(upToCount: 4 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// "2024-05-23 2352", local time.
    static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HHmm"
        return f.string(from: d)
    }

    /// A file or folder name without path separators or leading dots.
    static func safe(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        while t.hasPrefix(".") { t.removeFirst() }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? "Untitled" : String(t.prefix(120))
    }

    /// `url`, or "name (2).ext", "name (3).ext"… if it exists.
    static func unique(_ url: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return url }
        let ext = url.pathExtension, base = url.deletingPathExtension().lastPathComponent
        let dir = url.deletingLastPathComponent()
        for i in 2... {
            let c = dir.appending(path: ext.isEmpty ? "\(base) (\(i))" : "\(base) (\(i)).\(ext)")
            if !fm.fileExists(atPath: c.path) { return c }
        }
        return url
    }

    static func csv(_ s: String) -> String {
        s.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" }) ? "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : s
    }
}
