import Foundation

/// Folders Reclaim writes to. Never inside the repo or iCloud Drive.
public enum ReclaimPaths {
    private static var library: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library")
    }
    /// ~/Library/Application Support/Reclaim — index and journal.
    public static var support: URL { library.appending(path: "Application Support/Reclaim") }
    /// ~/Library/Caches/Reclaim — disposable.
    public static var caches: URL { library.appending(path: "Caches/Reclaim") }
    /// Temp copies (chat.db snapshots, downloaded media). Deleted after use.
    public static var work: URL { caches.appending(path: "work") }
}
