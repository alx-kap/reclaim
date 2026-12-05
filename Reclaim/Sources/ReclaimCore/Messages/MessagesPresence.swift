import Foundation

/// Which attachments are still in Messages, read from a fresh snapshot of chat.db. Used to tick
/// items off live while the user deletes them in Messages. Read-only (CLAUDE.md).
public enum MessagesPresence {
    /// The guids among `guids` that still have an attachment row.
    public static func present(_ guids: Set<String>, database: URL = ChatDBSnapshot.liveDatabaseURL) throws -> Set<String> {
        let snapshot = try ChatDBSnapshot.make(from: database)
        defer { snapshot.remove() }
        let db = try snapshot.open()
        var found = Set<String>()
        try db.query("SELECT guid FROM attachment") { row in
            if let g = row.string(0), guids.contains(g) { found.insert(g) }
        }
        return found
    }

    /// A signature of the live database files (sizes and dates); it changes when Messages writes.
    public static func signature(database: URL = ChatDBSnapshot.liveDatabaseURL) -> String {
        ["", "-wal"].map { suffix -> String in
            let a = try? FileManager.default.attributesOfItem(atPath: database.path + suffix)
            let size = (a?[.size] as? NSNumber)?.int64Value ?? -1
            let date = (a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\(size)@\(date)"
        }.joined(separator: "|")
    }

    /// Polls the database files every `interval` seconds and yields the still-present guids
    /// whenever Messages has written. Ends when the task is cancelled.
    public static func watch(_ guids: Set<String>, interval: Duration = .seconds(2),
                             database: URL = ChatDBSnapshot.liveDatabaseURL) -> AsyncStream<Set<String>> {
        AsyncStream { continuation in
            let task = Task.detached(priority: .utility) {
                var last = ""
                while !Task.isCancelled {
                    let sig = signature(database: database)
                    if sig != last, let now = try? present(guids, database: database) {
                        last = sig
                        continuation.yield(now)
                    }
                    try? await Task.sleep(for: interval)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
