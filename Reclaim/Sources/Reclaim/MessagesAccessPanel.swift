import AppKit
import ReclaimCore

/// Asks for the Messages folders with open panels instead of Full Disk Access
/// (ARCHITECTURE.md → S3b). Each panel opens on its folder with the folder's contents greyed
/// out, so the only thing Allow can choose is the folder itself.
@MainActor
enum MessagesAccessPanel {
    /// One panel per folder, in order. Stops at the first Cancel.
    static func request(_ folders: [MessagesAccess.Folder]) async {
        for (index, folder) in folders.enumerated() {
            let step = folders.count > 1 ? "Step \(index + 1) of \(folders.count): " : ""
            guard await ask(for: folder, message: step + message(for: folder)) else { return }
        }
    }

    private static func message(for folder: MessagesAccess.Folder) -> String {
        switch folder {
        case .messages: "Click Allow to let Reclaim read your Messages history."
        case .attachments: "Click Allow to let Reclaim read your Messages attachments."
        }
    }

    private static func ask(for folder: MessagesAccess.Folder, message: String) async -> Bool {
        let panel = NSOpenPanel()
        let delegate = FolderOnly(folder: folder)
        panel.delegate = delegate
        panel.directoryURL = MessagesAccess.url(of: folder)
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Allow"
        panel.message = message
        let response = if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            await panel.beginSheetModal(for: window)
        } else {
            panel.runModal()
        }
        defer { withExtendedLifetime(delegate) {} }
        guard response == .OK, let url = panel.url, MessagesAccess.isExpected(url, for: folder) else { return false }
        MessagesAccess.remember(url, as: folder)
        return true
    }
}

/// Enables only the requested folder and the folders above it (the way back), and refuses
/// anything else Allow might be pressed on.
@MainActor
private final class FolderOnly: NSObject, NSOpenSavePanelDelegate {
    let folder: MessagesAccess.Folder
    private let target: String

    init(folder: MessagesAccess.Folder) {
        self.folder = folder
        target = MessagesAccess.url(of: folder).resolvingSymlinksInPath().standardizedFileURL.path
    }

    func panel(_ sender: Any, shouldEnable url: URL) -> Bool {
        let path = url.resolvingSymlinksInPath().standardizedFileURL.path
        return path == target || target.hasPrefix(path.hasSuffix("/") ? path : path + "/")
    }

    func panel(_ sender: Any, validate url: URL) throws {
        guard !MessagesAccess.isExpected(url, for: folder) else { return }
        let name = folder == .messages ? "Messages" : "Attachments"
        throw NSError(domain: "Reclaim", code: 1, userInfo: [
            NSLocalizedDescriptionKey: "Choose the \(name) folder.",
            NSLocalizedRecoverySuggestionErrorKey: MessagesAccess.url(of: folder).path,
        ])
    }
}
