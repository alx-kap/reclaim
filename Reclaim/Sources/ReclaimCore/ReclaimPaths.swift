import Foundation

/// Folders Reclaim writes to. Never inside the repo or iCloud Drive.
/// In demo mode (`--demo`, see `DemoLibrary`) both point inside ~/Library/Caches/Reclaim Demo,
/// so screenshot sessions never touch the real index, journal or settings files.
public enum ReclaimPaths {
    private static var library: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library")
    }
    /// ~/Library/Caches/Reclaim Demo — demo mode's stock photos and state.
    public static var demo: URL { library.appending(path: "Caches/Reclaim Demo") }
    /// ~/Library/Application Support/Reclaim — index and journal.
    public static var support: URL {
        DemoLibrary.isActive ? demo.appending(path: "support") : library.appending(path: "Application Support/Reclaim")
    }
    /// ~/Library/Caches/Reclaim — disposable.
    public static var caches: URL {
        DemoLibrary.isActive ? demo.appending(path: "caches") : library.appending(path: "Caches/Reclaim")
    }
    /// Temp copies (chat.db snapshots, downloaded media). Deleted after use.
    public static var work: URL { caches.appending(path: "work") }
}
