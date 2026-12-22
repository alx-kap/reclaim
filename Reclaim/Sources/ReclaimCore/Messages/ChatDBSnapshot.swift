import Foundation

/// A read-only copy of Messages' chat.db (+ -wal, -shm) in our cache folder.
///
/// We never open the live database: Messages may be writing to it, and CLAUDE.md forbids
/// touching anything under ~/Library/Messages. Copying needs Messages access (MessagesAccess).
public struct ChatDBSnapshot {
    public static var liveDatabaseURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Messages/chat.db")
    }

    public let directory: URL
    public var databaseURL: URL { directory.appending(path: "chat.db") }

    /// Copies chat.db and its WAL/SHM side files into a fresh folder under `parent`.
    public static func make(from source: URL = liveDatabaseURL,
                            in parent: URL = ReclaimPaths.work) throws -> ChatDBSnapshot {
        let fm = FileManager.default
        let dir = parent.appending(path: "chatdb-\(UUID().uuidString)")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        do {
            for suffix in ["", "-wal", "-shm"] {
                let src = URL(fileURLWithPath: source.path + suffix)
                guard suffix.isEmpty || fm.fileExists(atPath: src.path) else { continue }
                try fm.copyItem(at: src, to: dir.appending(path: "chat.db" + suffix))
            }
        } catch {
            try? fm.removeItem(at: dir)   // no access or no database: don't leave an empty folder
            throw error
        }
        return ChatDBSnapshot(directory: dir)
    }

    /// Opens the copy read-only. SQLite applies the copied WAL on open; it may need to
    /// create a -shm in the snapshot folder, which is our own folder, so that's fine.
    public func open() throws -> SQLiteDatabase {
        try SQLiteDatabase(path: databaseURL.path, readOnly: true)
    }

    public func remove() {
        try? FileManager.default.removeItem(at: directory)
    }
}
