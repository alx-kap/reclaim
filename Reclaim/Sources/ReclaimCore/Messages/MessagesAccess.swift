import Foundation

/// Read access to Messages data, granted by choosing two folders in an open panel instead of
/// Full Disk Access (ARCHITECTURE.md → S3b). macOS protects `~/Library/Messages` and its
/// `Attachments` folder separately, so each needs its own pick. Full Disk Access still works:
/// with it, both checks pass.
public enum MessagesAccess {
    /// The two folders the user picks, in the order Reclaim asks for them.
    public enum Folder: String, CaseIterable, Sendable {
        case messages      // ~/Library/Messages: chat.db
        case attachments   // ~/Library/Messages/Attachments: the files
    }

    public enum Status: Equatable, Sendable {
        case granted
        /// Folders still to pick, in order (never empty).
        case needs([Folder])
        case noMessagesDatabase  // Messages has never been used on this Mac
        case error(String)

        public var isGranted: Bool { self == .granted }
    }

    public static var messagesFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Messages")
    }

    public static func url(of folder: Folder, in messages: URL = messagesFolder) -> URL {
        switch folder {
        case .messages: messages
        case .attachments: messages.appending(path: "Attachments")
        }
    }

    /// Checks both folders by trying to read them. There is no API to ask macOS directly.
    public static func check(messages: URL = messagesFolder) -> Status {
        var needs: [Folder] = []
        switch databaseStatus(path: messages.appending(path: "chat.db").path) {
        case .readable: break
        case .denied: needs.append(.messages)
        case .missing: return .noMessagesDatabase
        case .failed(let e): return .error(e)
        }
        switch folderStatus(path: url(of: .attachments, in: messages).path) {
        case .readable, .missing: break  // no Attachments folder: nothing was ever received
        case .denied: needs.append(.attachments)
        case .failed(let e): return .error(e)
        }
        return needs.isEmpty ? .granted : .needs(needs)
    }

    public enum PathStatus: Equatable, Sendable {
        case readable, denied, missing
        case failed(String)
    }

    /// Opens chat.db read-only and closes it again.
    public static func databaseStatus(path: String) -> PathStatus {
        let fd = Darwin.open(path, O_RDONLY)
        if fd >= 0 { Darwin.close(fd); return .readable }
        return status(errno)
    }

    static func folderStatus(path: String) -> PathStatus {
        guard let dir = opendir(path) else { return status(errno) }
        closedir(dir)
        return .readable
    }

    private static func status(_ code: Int32) -> PathStatus {
        switch code {
        case EPERM, EACCES: .denied
        case ENOENT: .missing
        default: .failed(String(cString: strerror(code)))
        }
    }

    /// True when `url` is the folder Reclaim asked for (the panel lets people wander off).
    public static func isExpected(_ url: URL, for folder: Folder, in messages: URL = messagesFolder) -> Bool {
        url.resolvingSymlinksInPath().standardizedFileURL.path
            == Self.url(of: folder, in: messages).resolvingSymlinksInPath().standardizedFileURL.path
    }

    // MARK: Bookmarks

    // macOS keeps the grant on its own after a pick (S3b). The bookmarks are a second line in
    // case it doesn't on some system: resolving one restores access for this run.

    private static func defaultsKey(_ folder: Folder) -> String { "messagesAccess.bookmark.\(folder.rawValue)" }

    /// Saves a security-scoped bookmark for a folder the user just picked.
    public static func remember(_ url: URL, as folder: Folder, defaults: UserDefaults = .standard) {
        guard let data = try? url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                               includingResourceValuesForKeys: nil, relativeTo: nil) else { return }
        defaults.set(data, forKey: defaultsKey(folder))
    }

    /// Resolves saved bookmarks and starts access for this run. Call once at launch.
    public static func restore(defaults: UserDefaults = .standard) {
        for folder in Folder.allCases {
            guard let data = defaults.data(forKey: defaultsKey(folder)) else { continue }
            var stale = false
            guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope],
                                     relativeTo: nil, bookmarkDataIsStale: &stale) else { continue }
            _ = url.startAccessingSecurityScopedResource()  // held for the app's lifetime
            if stale { remember(url, as: folder, defaults: defaults) }
        }
    }
}
