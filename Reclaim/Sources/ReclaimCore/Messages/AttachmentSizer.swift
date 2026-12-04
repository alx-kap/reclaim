import Foundation

/// Measures attachments on disk. chat.db's `total_bytes` misses the Live Photo `.mov` that
/// Messages stores next to the `.heic` in the attachment's own `<GUID>` folder, so we look at
/// each attachment folder: the referenced file, plus files in it that no row references.
///
/// Unreferenced files are split in two (ARCHITECTURE.md → MessagesScanner):
/// - `largestMovieBytes`: the largest `.mov` directly in the folder — for an image, its Live Photo video;
/// - `otherBytes`: everything else (extra `.mov` copies, subfolders). Same-size copies sit next to
///   most videos, so these are local-disk duplicates, not iCloud storage.
public enum AttachmentSizer {
    public struct Size: Equatable, Sendable {
        public var fileBytes: Int64?
        public var largestMovieBytes: Int64 = 0
        public var otherBytes: Int64 = 0
    }

    /// Folders with more entries than this aren't an attachment's own folder; siblings there
    /// are not attributed (protects against attachments stored loose in a shared folder).
    public static let maxEntriesInAttachmentFolder = 16

    /// - Parameter paths: rowID → absolute path (only rows that have a filename).
    /// Unreferenced files in a folder are attributed once, to the lowest rowID in that folder.
    public static func measure(_ paths: [Int64: String]) -> [Int64: Size] {
        var result: [Int64: Size] = [:]
        var byDir: [String: [Int64]] = [:]
        // Compare by inode, not by name: names in chat.db and on disk can differ in Unicode normalization.
        var referenced = Set<FileID>()
        for (row, path) in paths {
            var st = stat()
            if lstat(path, &st) == 0 {
                result[row] = Size(fileBytes: Int64(st.st_size))
                referenced.insert(FileID(st))
                byDir[(path as NSString).deletingLastPathComponent, default: []].append(row)
            } else {
                result[row] = Size(fileBytes: nil)
            }
        }
        for (dir, rows) in byDir {
            let (movie, other) = unreferencedBytes(in: dir, referenced: referenced)
            result[rows.min()!]!.largestMovieBytes = movie
            result[rows.min()!]!.otherBytes = other
        }
        return result
    }

    struct FileID: Hashable {
        let dev: Int32
        let ino: UInt64
        init(_ st: stat) { dev = st.st_dev; ino = st.st_ino }
    }

    /// (largest top-level unreferenced `.mov`, all other unreferenced bytes two levels deep).
    static func unreferencedBytes(in dir: String, referenced: Set<FileID>) -> (Int64, Int64) {
        let fm = FileManager.default
        guard let top = try? fm.contentsOfDirectory(atPath: dir),
              top.count <= maxEntriesInAttachmentFolder,
              let e = fm.enumerator(atPath: dir) else { return (0, 0) }
        var total: Int64 = 0
        var largestMovie: Int64 = 0
        while let rel = e.nextObject() as? String {
            if e.level > 2 { e.skipDescendants(); continue }
            var st = stat()
            let full = (dir as NSString).appendingPathComponent(rel)
            guard lstat(full, &st) == 0, (st.st_mode & S_IFMT) == S_IFREG else { continue }
            if referenced.contains(FileID(st)) { continue }
            let size = Int64(st.st_size)
            total += size
            if e.level == 1, (rel as NSString).pathExtension.lowercased() == "mov" {
                largestMovie = max(largestMovie, size)
            }
        }
        return (largestMovie, total - largestMovie)
    }
}
