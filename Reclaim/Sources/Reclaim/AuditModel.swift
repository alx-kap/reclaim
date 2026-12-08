import Foundation
import Observation
import ReclaimCore

enum ScanState: Equatable {
    case idle
    case running(String, fraction: Double?)
    case failed(String)

    var isRunning: Bool { if case .running = self { true } else { false } }
}

/// App state. Owns the scan tasks (never tie a scan to a view's `.task`, ARCHITECTURE.md →
/// Concurrency). Read-only: nothing here changes Photos or Messages.
@MainActor @Observable
final class AuditModel {
    // Permissions
    var photosAccess = DemoLibrary.isActive ? .authorized : PhotoLibraryAccess.status
    /// Messages folders picked in an open panel (or Full Disk Access). Bookmarks are restored first.
    var messagesAccess: MessagesAccess.Status = { MessagesAccess.restore(); return MessagesAccess.check() }()
    /// The folder panels are showing (between the two steps the status is half done; don't say so).
    var isRequestingMessages = false
    var contactsAccess = ContactNameResolver.authorizationStatus == .authorized

    // Data
    /// Free iCloud space from `brctl quota` (nil until read, or when it can't be read).
    var icloudFreeBytes: Int64?
    var photos: AuditIndexer.PhotosData?
    var messages: AuditIndexer.MessagesData?
    var levers: [Lever] = []
    var photosBreakdown: PhotosBreakdown?
    var messagesBreakdown: MessagesBreakdown?
    private(set) var contacts: ContactNameResolver?

    var photosScan: ScanState = .idle
    var messagesScan: ScanState = .idle
    /// "Already in Photos": best match per attachment ROWID (M2).
    var photoMatches: [Int64: PhotosMatcher.Match] = [:]
    /// Count and bytes already in Photos, per chat ROWID.
    var inPhotosByChat: [Int64: (count: Int, bytes: Int64)] = [:]
    var inPhotosTotal: (count: Int, bytes: Int64) = (0, 0)
    var matchScan: ScanState = .idle
    /// Ranked suggestions per chat ROWID (M2 triage).
    var triage: [Int64: ConversationTriage] = [:]
    /// Attachment guids in the latest scan (Clean Up Messages starts from these).
    var presentAttachmentGUIDs: Set<String> = []
    /// Free iCloud space noted once a day, read from the Mac (no typing).
    var freeSpaceLog = FreeSpaceLog.load() { didSet { try? freeSpaceLog.save() } }

    /// "Before" point for verifying savings (M2 task 7).
    var savingsBaseline: SavingsBaseline? = SavingsBaseline.load() { didSet { try? savingsBaseline?.save() } }
    private var matchTask: Task<Void, Never>?
    var storeError: String?

    var onboardingDone = DemoLibrary.isActive || UserDefaults.standard.bool(forKey: "onboardingDone") {
        didSet { UserDefaults.standard.set(onboardingDone, forKey: "onboardingDone") }
    }

    private var indexer: AuditIndexer?
    private var photosTask: Task<Void, Never>?
    private var messagesTask: Task<Void, Never>?

    init() {
        do { indexer = AuditIndexer(store: try IndexStore()) } catch { storeError = "\(error)" }
    }

    // MARK: Permissions

    func refreshPermissions() {
        if DemoLibrary.isActive {   // Screenshot mode: show everything as allowed; nothing is read.
            photosAccess = .authorized; messagesAccess = .granted; contactsAccess = true
            return
        }
        photosAccess = PhotoLibraryAccess.status
        messagesAccess = MessagesAccess.check()
        contactsAccess = ContactNameResolver.authorizationStatus == .authorized
    }

    /// PhotoKit may be used. Before this, any library call makes macOS ask for access, so
    /// nothing touches the library until the person clicks Allow in Reclaim.
    var hasPhotosAccess: Bool { photosAccess == .authorized || photosAccess == .limited }

    func requestPhotos() async {
        photosAccess = await PhotoLibraryAccess.request()
        if hasPhotosAccess { rescanPhotos() }
    }

    /// Asks for whichever Messages folders are still missing, then reads Messages.
    func allowMessages() async {
        guard !isRequestingMessages else { return }
        if case .needs(let folders) = MessagesAccess.check() {
            isRequestingMessages = true
            await MessagesAccessPanel.request(folders)
            isRequestingMessages = false
        }
        messagesAccess = MessagesAccess.check()
        if messagesAccess.isGranted { rescanMessages() }
    }

    func requestContacts() async {
        contactsAccess = await ContactNameResolver.requestAccess()
        loadContacts()
    }

    func refreshICloudQuota() {
        if DemoLibrary.isActive { icloudFreeBytes = DemoLibrary.icloudFreeBytes; return }
        Task {
            if let free = await ICloudQuota.freeBytes() {
                icloudFreeBytes = free
                freeSpaceLog.note(free)
            }
        }
    }

    private func loadContacts() {
        guard contactsAccess, contacts == nil, !DemoLibrary.isActive else { return }
        let c = ContactNameResolver()
        if (try? c.load()) != nil { contacts = c }
    }

    // MARK: Loading and scanning

    /// Shows cached results at once, then refreshes whatever we have access to.
    func start() {
        refreshPermissions()
        refreshICloudQuota()
        loadContacts()
        if DemoLibrary.isActive { startDemo(); return }
        guard let indexer else { return }
        Task {
            let cached = await Task.detached { (try? indexer.cachedPhotos(), try? indexer.cachedMessages()) }.value
            if let p = cached.0, !p.assets.isEmpty { photos = p }
            if let m = cached.1, m.scannedAt != nil { messages = m }
            await recompute()
            rescanPhotos()
            rescanMessages()
        }
    }

    /// `--demo`: made-up library and Messages with stock photos, for screenshots (`DemoLibrary`).
    private func startDemo() {
        Task {
            let (p, m) = await Task.detached { (DemoLibrary.photos(), DemoLibrary.messages()) }.value
            photos = p
            messages = m
            await recompute()
        }
    }

    func rescanPhotos(forceFull: Bool = false) {
        guard let indexer, !photosScan.isRunning, !DemoLibrary.isActive else { return }
        guard hasPhotosAccess else { return }
        photosScan = .running(photos == nil ? "Reading your library…" : "Checking for changes…", fraction: nil)
        photosTask = Task {
            do {
                let result = try await indexer.refreshPhotos(forceFull: forceFull) { progress in
                    if case .photos(let done, let total) = progress, total > 0 {
                        Task { @MainActor in
                            self.photosScan = .running("Reading your library… \(done.formatted()) of \(total.formatted())",
                                                       fraction: Double(done) / Double(total))
                        }
                    }
                }
                _ = result
                photos = try await Task.detached { try indexer.cachedPhotos() }.value
                photosScan = .idle
                await recompute()
            } catch is CancellationError {
                photosScan = .idle
            } catch {
                photosScan = .failed("\(error)")
            }
        }
    }

    func rescanMessages() {
        guard let indexer, !messagesScan.isRunning, !DemoLibrary.isActive else { return }
        messagesAccess = MessagesAccess.check()
        guard messagesAccess.isGranted else { return }
        messagesScan = .running("Reading Messages…", fraction: nil)
        messagesTask = Task {
            do {
                messages = try await indexer.refreshMessages { progress in
                    if case .messages(let phase) = progress {
                        let text = switch phase {
                        case .copying: "Copying the Messages database…"
                        case .reading: "Reading Messages…"
                        case .measuring: "Measuring attachments…"
                        }
                        Task { @MainActor in self.messagesScan = .running(text, fraction: nil) }
                    }
                }
                messagesScan = .idle
                await recompute()
            } catch is CancellationError {
                messagesScan = .idle
            } catch {
                messagesScan = .failed("\(error)")
            }
        }
    }

    func cancelScans() {
        photosTask?.cancel()
        messagesTask?.cancel()
        matchTask?.cancel()
    }

    /// Levers and breakdowns, computed off the main actor.
    private func recompute() async {
        let assets = photos?.assets ?? []
        let attachments = messages?.attachments ?? []
        let conversations = messages?.conversations ?? []
        let (l, pb, mb) = await Task.detached {
            (SavingsEstimator().levers(assets: assets, attachments: attachments),
             PhotosBreakdown(assets: assets),
             MessagesBreakdown(attachments: attachments, conversations: conversations))
        }.value
        levers = l
        if messages != nil { presentAttachmentGUIDs = Set(attachments.map(\.guid)) }
        photosBreakdown = assets.isEmpty ? nil : pb
        messagesBreakdown = attachments.isEmpty && conversations.isEmpty ? nil : mb
        matchPhotos()
    }

    /// Looks for Messages attachments that are already in Photos. Runs once both scans are
    /// done; restarts when either changes. Read-only.
    func matchPhotos() {
        if DemoLibrary.isActive, let attachments = messages?.attachments {
            Task { await applyMatches(DemoLibrary.matches(attachments: attachments), attachments: attachments) }
            return
        }
        guard hasPhotosAccess, !photosScan.isRunning, !messagesScan.isRunning,
              let assets = photos?.assets, !assets.isEmpty,
              let attachments = messages?.attachments, !attachments.isEmpty else { return }
        matchTask?.cancel()
        matchScan = .running("Looking for photos already in your library…", fraction: nil)
        matchTask = Task {
            do {
                let matcher = PhotosMatcher(store: try MatchStore())
                let found = try await matcher.run(attachments: attachments, assets: assets) { p in
                    Task { @MainActor in
                        guard self.matchScan.isRunning else { return }
                        self.matchScan = .running("Looking for photos already in your library…",
                                                  fraction: Double(p.done) / Double(max(p.total, 1)))
                    }
                }
                try Task.checkCancellation()
                var byRow: [Int64: PhotosMatcher.Match] = [:]
                for m in found { byRow[m.attachmentRowID] = m }
                await applyMatches(byRow, attachments: attachments)
            } catch is CancellationError {
            } catch {
                matchScan = .failed("\(error)")
            }
        }
    }

    private func applyMatches(_ byRow: [Int64: PhotosMatcher.Match], attachments: [AttachmentRecord]) async {
        var byChat: [Int64: (count: Int, bytes: Int64)] = [:]
        var total: (count: Int, bytes: Int64) = (0, 0)
        for a in attachments where byRow[a.rowID] != nil {
            total.count += 1; total.bytes += a.bytes
            if let c = a.chatRowID { byChat[c, default: (0, 0)].count += 1; byChat[c, default: (0, 0)].bytes += a.bytes }
        }
        let ranked = await Task.detached { ConversationTriage.make(attachments: attachments, inPhotos: Set(byRow.keys)) }.value
        triage = Dictionary(uniqueKeysWithValues: ranked.map { ($0.chatRowID, $0) })
        photoMatches = byRow
        inPhotosByChat = byChat
        inPhotosTotal = total
        matchScan = .idle
    }

    // MARK: Clean Up Messages

    /// Makes the current figures the "before" point.
    func setBaselineNow() {
        guard let measured = messagesBreakdown?.total.bytes else { return }
        savingsBaseline = SavingsBaseline(appleMessagesGB: nil, measuredBytes: measured)
    }


    // MARK: Export

    /// Writes the audit into a new folder inside `parent` and returns it.
    func export(to parent: URL) throws -> URL {
        let input = AuditExport.Input(assets: photos?.assets ?? [], photos: photosBreakdown, messages: messagesBreakdown,
                                      levers: levers, appleFiguresGB: [])
        return try AuditExport.write(input, to: parent) { self.title(for: $0) }
    }

    // MARK: Names

    /// Conversation title: its own name, else contact names (or handles) of the participants.
    func title(for c: ConversationRecord) -> String {
        if let n = c.displayName { return n }
        let names = c.participants.map { contacts?.name(for: $0) ?? DemoLibrary.name(forHandle: $0) ?? $0 }
        if names.isEmpty { return c.identifier }
        if names.count <= 3 { return names.joined(separator: ", ") }
        return names.prefix(3).joined(separator: ", ") + " +\(names.count - 3)"
    }

    func senderName(_ handle: String?) -> String {
        guard let handle else { return "Me" }
        return contacts?.name(for: handle) ?? DemoLibrary.name(forHandle: handle) ?? handle
    }
}
