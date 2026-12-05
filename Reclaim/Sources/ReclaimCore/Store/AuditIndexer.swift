import Foundation

/// Keeps the index up to date: loads cached results instantly, then refreshes Photos
/// (incrementally when it can) and Messages (always in full) and writes the results back.
public final class AuditIndexer: Sendable {
    public let store: IndexStore

    public init(store: IndexStore) { self.store = store }

    public struct PhotosData: Sendable {
        public var assets: [AssetRecord]
        public var scannedAt: Date?
    }

    public struct MessagesData: Sendable {
        public var attachments: [AttachmentRecord]
        public var conversations: [ConversationRecord]
        public var unassigned: ConversationRecord.Totals
        public var scannedAt: Date?
        /// Messages per day (see `KeepMessages`); empty until a scan has stored it.
        public var messageDayCounts: [Int: Int] = [:]
    }

    public enum PhotosRefresh: Sendable, Equatable {
        case full(assets: Int)
        case incremental(upserted: Int, deleted: Int)
    }

    public enum Progress: Sendable {
        case photos(done: Int, total: Int)
        case messages(MessagesScanner.Phase)
    }

    // MARK: Cache

    public func cachedPhotos() throws -> PhotosData {
        PhotosData(assets: try store.loadAssets(), scannedAt: try store.metaDate(.photosScannedAt))
    }

    public func cachedMessages() throws -> MessagesData {
        let attachments = try store.loadAttachments()
        let (conversations, unassigned) = try store.loadConversations(attachments: attachments)
        let days = try store.meta(.messagesDayCounts).flatMap { try? JSONDecoder().decode([Int: Int].self, from: $0) } ?? [:]
        return MessagesData(attachments: attachments, conversations: conversations, unassigned: unassigned,
                            scannedAt: try store.metaDate(.messagesScannedAt), messageDayCounts: days)
    }

    // MARK: Refresh

    /// Incremental when a change token is stored and history reaches back to it, else full.
    @discardableResult
    public func refreshPhotos(forceFull: Bool = false,
                              progress: @Sendable (Progress) -> Void = { _ in }) async throws -> PhotosRefresh {
        if !forceFull, let token = try store.meta(.photosChangeToken) {
            do {
                let changes = try await Task.detached(priority: .utility) {
                    try PhotoScanner.changes(since: token)
                }.value
                try store.applyAssetChanges(upserted: changes.upserted, deleted: changes.deleted,
                                            albumCounts: changes.albumCounts)
                try store.setMeta(.photosChangeToken, changes.token)
                try store.setMetaDate(.photosScannedAt, Date())
                return .incremental(upserted: changes.upserted.count, deleted: changes.deleted.count)
            } catch PhotoScanner.ChangeError.needsFullScan {
                // fall through to a full scan
            }
        }
        let token = try PhotoScanner.currentChangeToken()
        var records: [AssetRecord] = []
        var finished = false
        for try await event in PhotoScanner().scan() {
            switch event {
            case .batch(let b): records += b
            case .progress(let done, let total): progress(.photos(done: done, total: total))
            case .finished: finished = true
            case .started: break
            }
        }
        // A stream read from a cancelled task just ends (ARCHITECTURE.md → Concurrency).
        guard finished else { throw CancellationError() }
        try store.replaceAssets(records)
        try store.setMeta(.photosChangeToken, token)
        try store.setMetaDate(.photosScannedAt, Date())
        return .full(assets: records.count)
    }

    public func refreshMessages(scanner: MessagesScanner = MessagesScanner(),
                                progress: @Sendable (Progress) -> Void = { _ in }) async throws -> MessagesData {
        var result: MessagesScanner.Result?
        for try await event in scanner.scan() {
            switch event {
            case .progress(let phase, _, _): progress(.messages(phase))
            case .finished(let r): result = r
            }
        }
        guard let result else { throw CancellationError() }
        try store.replaceMessages(conversations: result.conversations, attachments: result.attachments)
        let now = Date()
        try store.setMetaDate(.messagesScannedAt, now)
        try store.setMeta(.messagesDayCounts, try JSONEncoder().encode(result.messageDayCounts))
        return MessagesData(attachments: result.attachments, conversations: result.conversations,
                            unassigned: result.unassigned, scannedAt: now, messageDayCounts: result.messageDayCounts)
    }
}
