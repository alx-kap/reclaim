import Foundation
import Testing
@testable import ReclaimCore

private func tempStoreURL() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "reclaim-index-\(UUID().uuidString)/index.sqlite")
}

private func cleanup(_ url: URL) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

private func asset(_ id: String, bytes: Int64 = 1_000, albums: Int = 0) -> AssetRecord {
    AssetRecord(localIdentifier: id, mediaKind: .video, subtypes: [.highFrameRate], source: .userLibrary,
                burstIdentifier: id == "B" ? "burst-1" : nil, burstSelection: id == "B" ? [.autoPick] : [],
                representsBurst: id == "B", isFavorite: true, isHidden: false, hasAdjustments: true,
                creationDate: Date(timeIntervalSince1970: 1_600_000_000.5), pixelWidth: 3840, pixelHeight: 2160,
                duration: 12.5, userAlbumCount: albums, resources: [
                    ResourceRecord(kind: .video, uti: "com.apple.quicktime-movie", filename: "\(id).MOV", bytes: bytes, isLocal: false),
                    ResourceRecord(kind: .other(16), uti: "x", filename: "y", bytes: 0, isLocal: nil),
                    ResourceRecord(kind: .fullSizeVideo, uti: "com.apple.quicktime-movie", filename: "r.mov", bytes: 5, isLocal: true),
                ])
}

@Test func assetsRoundTrip() throws {
    let url = tempStoreURL()
    defer { cleanup(url) }
    let store = try IndexStore(url: url)
    var noDate = asset("C")
    noDate.creationDate = nil
    noDate.source = .sharedAlbum
    let records = [asset("A"), asset("B", albums: 2), noDate]
    try store.replaceAssets(records)
    #expect(try store.loadAssets() == records)
    // Reopening reads the same data.
    #expect(try IndexStore(url: url).loadAssets() == records)
}

@Test func appliesIncrementalChanges() throws {
    let url = tempStoreURL()
    defer { cleanup(url) }
    let store = try IndexStore(url: url)
    try store.replaceAssets([asset("A"), asset("B"), asset("C", albums: 3)])
    try store.applyAssetChanges(upserted: [asset("B", bytes: 42), asset("D")], deleted: ["A"],
                                albumCounts: ["B": 1, "D": 2])
    let loaded = Dictionary(uniqueKeysWithValues: try store.loadAssets().map { ($0.localIdentifier, $0) })
    #expect(Set(loaded.keys) == ["B", "C", "D"])
    #expect(loaded["B"]!.resources.count == 3)              // replaced, not duplicated
    #expect(loaded["B"]!.bytes(of: .video) == 42)
    #expect(loaded["B"]!.userAlbumCount == 1)
    #expect(loaded["C"]!.userAlbumCount == 0)               // album counts rewritten for everyone
    #expect(loaded["D"]!.userAlbumCount == 2)
}

@Test func metaValues() throws {
    let url = tempStoreURL()
    defer { cleanup(url) }
    let store = try IndexStore(url: url)
    #expect(try store.meta(.photosChangeToken) == nil)
    try store.setMeta(.photosChangeToken, Data([1, 2, 3]))
    #expect(try store.meta(.photosChangeToken) == Data([1, 2, 3]))
    try store.setMeta(.photosChangeToken, nil)
    #expect(try store.meta(.photosChangeToken) == nil)
    let d = Date(timeIntervalSince1970: 1_796_000_000.25)
    try store.setMetaDate(.photosScannedAt, d)
    #expect(try store.metaDate(.photosScannedAt) == d)
}

@Test func schemaChangeResetsTheCache() throws {
    let url = tempStoreURL()
    defer { cleanup(url) }
    try IndexStore(url: url).replaceAssets([asset("A")])
    let raw = try SQLiteDatabase(path: url.path, readOnly: false)
    try raw.execute("PRAGMA user_version = 999")
    #expect(try IndexStore(url: url).loadAssets().isEmpty)
}

@Test func messagesRefreshIsStoredAndReloaded() async throws {
    let f = try makeChatFixture()
    defer { f.remove() }
    let url = tempStoreURL()
    defer { cleanup(url) }
    let indexer = AuditIndexer(store: try IndexStore(url: url))
    let fresh = try await indexer.refreshMessages(scanner: MessagesScanner(databaseURL: f.db, homeDirectory: f.home.path))
    let cached = try indexer.cachedMessages()
    #expect(cached.attachments == fresh.attachments)
    #expect(cached.conversations == fresh.conversations)
    #expect(cached.unassigned == fresh.unassigned)
    #expect(cached.scannedAt != nil)
    #expect(cached.attachments.count == 7)
    // A second scan replaces rather than appends.
    _ = try await indexer.refreshMessages(scanner: MessagesScanner(databaseURL: f.db, homeDirectory: f.home.path))
    #expect(try indexer.cachedMessages().attachments.count == 7)
}
