import Foundation

/// Removes temp files left behind when Reclaim quit or crashed before it could clean up.
/// Run at launch. Only touches Reclaim's own work folder.
public enum WorkCleaner {
    /// Deletes replace folders of items that no longer need them, and previews and Messages
    /// snapshots older than `age` (a newer one may belong to another running copy of Reclaim).
    public static func sweep(journal: ReplaceJournal, root: URL = ReclaimPaths.work,
                             age: TimeInterval = 24 * 3600, now: Date = Date()) throws {
        let fm = FileManager.default
        func children(_ url: URL) -> [URL] {
            (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        }
        func isOld(_ url: URL) -> Bool {
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return false }
            return now.timeIntervalSince(date) > age
        }

        let batches = children(root.appending(path: "replace"))
        // Read after listing: an item is journaled before its folder is made, so every folder
        // of an item in progress is covered.
        let needed = Set(try journal.items().filter(\.state.needsFiles).map(\.id))
        for batch in batches {
            for item in children(batch) where Int64(item.lastPathComponent).map({ !needed.contains($0) }) ?? false {
                try? fm.removeItem(at: item)
            }
            removeIfEmpty(batch)
        }
        for folder in children(root) where folder.lastPathComponent.hasPrefix("chatdb-") && isOld(folder) {
            try? fm.removeItem(at: folder)
        }
        for folder in children(root.appending(path: "preview")) where isOld(folder) {
            try? fm.removeItem(at: folder)
        }
    }

    /// `rmdir`: does nothing when the folder still has files.
    static func removeIfEmpty(_ folder: URL) { rmdir(folder.path) }
}
