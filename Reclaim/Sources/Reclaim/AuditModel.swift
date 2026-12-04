import Foundation
import Observation
import ReclaimCore

/// The figures Apple shows in Settings → Apple Account → iCloud, typed in by the user (GB).
/// There is no API for them (PLAN.md §3).
struct AppleFigures: Codable, Equatable {
    var photosGB: Double?
    var messagesGB: Double?
    var backupsGB: Double?
    var otherGB: Double?
    var planGB: Double?

    static let defaultsKey = "appleFigures"

    static func load() -> AppleFigures {
        guard let d = UserDefaults.standard.data(forKey: defaultsKey),
              let f = try? JSONDecoder().decode(AppleFigures.self, from: d) else { return AppleFigures() }
        return f
    }

    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.defaultsKey) }
    }
}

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
    var photosAccess = PhotoLibraryAccess.status
    var fullDiskAccess = FullDiskAccess.check()
    var contactsAccess = ContactNameResolver.authorizationStatus == .authorized

    // Data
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
    /// Guided deletion (M2): what the user plans to delete in Messages, and what's still there.
    var checklist: [CleanupItem] = CleanupStore().load()
    var presentAttachmentGUIDs: Set<String> = []
    /// "Before" point for verifying savings (M2 task 7).
    var savingsBaseline: SavingsBaseline? = SavingsBaseline.load() { didSet { try? savingsBaseline?.save() } }
    private var matchTask: Task<Void, Never>?
    var storeError: String?

    var appleFigures = AppleFigures.load() { didSet { appleFigures.save() } }
    var onboardingDone = UserDefaults.standard.bool(forKey: "onboardingDone") {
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
        photosAccess = PhotoLibraryAccess.status
        fullDiskAccess = FullDiskAccess.check()
        contactsAccess = ContactNameResolver.authorizationStatus == .authorized
    }

    func requestPhotos() async {
        photosAccess = await PhotoLibraryAccess.request()
    }

    func requestContacts() async {
        contactsAccess = await ContactNameResolver.requestAccess()
        loadContacts()
    }

    private func loadContacts() {
        guard contactsAccess, contacts == nil else { return }
        let c = ContactNameResolver()
        if (try? c.load()) != nil { contacts = c }
    }

    // MARK: Loading and scanning

    /// Shows cached results at once, then refreshes whatever we have access to.
    func start() {
        refreshPermissions()
        loadContacts()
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

    func rescanPhotos(forceFull: Bool = false) {
        guard let indexer, !photosScan.isRunning else { return }
        guard photosAccess == .authorized || photosAccess == .limited else { return }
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
        guard let indexer, !messagesScan.isRunning else { return }
        fullDiskAccess = FullDiskAccess.check()
        guard fullDiskAccess == .granted else { return }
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
        guard !photosScan.isRunning, !messagesScan.isRunning,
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
            } catch is CancellationError {
            } catch {
                matchScan = .failed("\(error)")
            }
        }
    }

    // MARK: Checklist

    func checklistItem(chat: Int64, kind: CleanupItem.Kind) -> CleanupItem? {
        checklist.first { $0.chatRowID == chat && $0.kind == kind && $0.doneAt == nil }
    }

    /// Adds (or refreshes) a conversation's suggestion to the checklist.
    func addToChecklist(_ chat: ConversationRecord, kind: CleanupItem.Kind) {
        let xs = CleanupItem.attachments(for: kind, chatRowID: chat.rowID, in: messages?.attachments ?? [],
                                         inPhotos: Set(photoMatches.keys))
        guard !xs.isEmpty else { return }
        checklist.removeAll { $0.chatRowID == chat.rowID && $0.kind == kind && $0.doneAt == nil }
        if savingsBaseline == nil { setBaselineNow() }
        checklist.append(CleanupItem(chatRowID: chat.rowID, chatGUID: chat.guid, kind: kind,
                                     attachments: Dictionary(xs.map { ($0.guid, $0.bytes) }, uniquingKeysWith: { a, _ in a })))
        saveChecklist()
    }

    func removeFromChecklist(_ id: UUID) {
        checklist.removeAll { $0.id == id }
        saveChecklist()
    }

    func markDone(_ id: UUID, _ done: Bool = true) {
        guard let i = checklist.firstIndex(where: { $0.id == id }) else { return }
        checklist[i].doneAt = done ? Date() : nil
        saveChecklist()
    }

    /// Makes the current figures the "before" point.
    func setBaselineNow() {
        guard let measured = messagesBreakdown?.total.bytes else { return }
        savingsBaseline = SavingsBaseline(appleMessagesGB: appleFigures.messagesGB, measuredBytes: measured)
    }

    private func saveChecklist() { try? CleanupStore().save(checklist) }

    // MARK: Export

    /// Writes the audit into a new folder inside `parent` and returns it.
    func export(to parent: URL) throws -> URL {
        let f = appleFigures
        let figures: [(String, Double)] = [("Photos", f.photosGB), ("Messages", f.messagesGB), ("Backups", f.backupsGB),
                                           ("Everything else", f.otherGB), ("Plan", f.planGB)]
            .compactMap { name, v in v.map { (name, $0) } }
        let input = AuditExport.Input(assets: photos?.assets ?? [], photos: photosBreakdown, messages: messagesBreakdown,
                                      levers: levers, appleFiguresGB: figures)
        return try AuditExport.write(input, to: parent) { self.title(for: $0) }
    }

    // MARK: Names

    /// Conversation title: its own name, else contact names (or handles) of the participants.
    func title(for c: ConversationRecord) -> String {
        if let n = c.displayName { return n }
        let names = c.participants.map { contacts?.name(for: $0) ?? $0 }
        if names.isEmpty { return c.identifier }
        if names.count <= 3 { return names.joined(separator: ", ") }
        return names.prefix(3).joined(separator: ", ") + " +\(names.count - 3)"
    }

    func senderName(_ handle: String?) -> String {
        guard let handle else { return "Me" }
        return contacts?.name(for: handle) ?? handle
    }
}
