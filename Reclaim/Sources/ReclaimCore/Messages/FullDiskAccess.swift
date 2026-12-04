import Foundation

/// Detects Full Disk Access by trying to read chat.db. There is no API to query FDA directly.
public enum FullDiskAccess {
    public enum Status: Equatable, Sendable {
        case granted
        case denied              // EPERM/EACCES: the app isn't in Full Disk Access (or is switched off)
        case noMessagesDatabase  // Messages has never been used on this Mac
        case error(String)
    }

    public static func check(path: String = ChatDBSnapshot.liveDatabaseURL.path) -> Status {
        let fd = Darwin.open(path, O_RDONLY)
        if fd >= 0 {
            Darwin.close(fd)
            return .granted
        }
        switch errno {
        case EPERM, EACCES: return .denied
        case ENOENT: return .noMessagesDatabase
        default: return .error(String(cString: strerror(errno)))
        }
    }

    /// Opens System Settings → Privacy & Security → Full Disk Access.
    public static let settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!
}
