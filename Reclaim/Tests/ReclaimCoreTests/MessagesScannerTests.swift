import Foundation
import Testing
@testable import ReclaimCore

/// A fake home with ~/Library/Messages/chat.db and an Attachments folder. No real data.
struct ChatFixture {
    let home: URL
    var db: URL { home.appending(path: "Library/Messages/chat.db") }

    init() throws {
        home = FileManager.default.temporaryDirectory.appending(path: "reclaim-msg-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home.appending(path: "Library/Messages/Attachments"),
                                                withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }

    /// Writes `bytes` bytes at ~/Library/Messages/Attachments/<rel>, returns the "~/…" filename.
    @discardableResult
    func file(_ rel: String, bytes: Int) throws -> String {
        let url = home.appending(path: "Library/Messages/Attachments/\(rel)")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(count: bytes).write(to: url)
        return "~/Library/Messages/Attachments/\(rel)"
    }

    func build(_ sql: String) throws {
        let w = try SQLiteDatabase(path: db.path, readOnly: false)
        try w.execute("""
            CREATE TABLE handle (ROWID INTEGER PRIMARY KEY, id TEXT, service TEXT);
            CREATE TABLE chat (ROWID INTEGER PRIMARY KEY, guid TEXT, chat_identifier TEXT, display_name TEXT, style INTEGER);
            CREATE TABLE message (ROWID INTEGER PRIMARY KEY, guid TEXT, handle_id INTEGER, is_from_me INTEGER, date INTEGER, cache_has_attachments INTEGER);
            CREATE TABLE attachment (ROWID INTEGER PRIMARY KEY, guid TEXT, created_date INTEGER, filename TEXT, uti TEXT,
                mime_type TEXT, transfer_state INTEGER, is_outgoing INTEGER, transfer_name TEXT, total_bytes INTEGER,
                is_sticker INTEGER, hide_attachment INTEGER);
            CREATE TABLE message_attachment_join (message_id INTEGER, attachment_id INTEGER);
            CREATE TABLE chat_message_join (chat_id INTEGER, message_id INTEGER, message_date INTEGER);
            CREATE TABLE chat_handle_join (chat_id INTEGER, handle_id INTEGER);
            """ + sql)
    }
}

// 2023-03-07 in chat.db nanoseconds.
private let t1: Int64 = 700_000_000 * 1_000_000_000
private let t2: Int64 = 710_000_000 * 1_000_000_000

func makeChatFixture() throws -> ChatFixture {
    let f = try ChatFixture()
    let heic = try f.file("ab/01/GUID-1/IMG_1.HEIC", bytes: 2_000)
    try f.file("ab/01/GUID-1/IMG_1.MOV", bytes: 3_000)            // Live Photo video, no row
    try f.file("ab/01/GUID-1/IMG_1 copy.MOV", bytes: 1_000)       // smaller extra .mov → extra local
    try f.file("ab/01/GUID-1/sub/preview.dat", bytes: 50)         // subfolder → extra local
    let sticker = try f.file("cd/02/GUID-3/sticker.png", bytes: 100)
    let shared = try f.file("ef/03/GUID-6/clip.mov", bytes: 9_000)
    try f.file("ef/03/GUID-6/clip-1.mov", bytes: 9_000)            // same-size copy next to a video
    let nfd = try f.file("aa/04/GUID-7/Cafe\u{0301}.jpg", bytes: 700)  // decomposed é on disk
    try f.build("""
        INSERT INTO handle VALUES (1, '+15551234567', 'iMessage'), (2, 'ann@example.com', 'iMessage'), (3, '+447700900123', 'SMS');
        INSERT INTO chat VALUES (1, 'iMessage;-;+15551234567', '+15551234567', '', 45),
                                (2, 'iMessage;+;chat99', 'chat99', 'Family', 43);
        INSERT INTO chat_handle_join VALUES (1, 1), (2, 2), (2, 3);
        INSERT INTO message VALUES (1, 'm1', 1, 0, \(t1), 1), (2, 'm2', 0, 1, \(t2), 1), (3, 'm3', 2, 0, \(t1), 1),
                                   (4, 'm4', 3, 0, \(t1), 1), (6, 'm6', 1, 0, \(t2), 1), (7, 'm7', 1, 0, \(t1), 1);
        INSERT INTO chat_message_join VALUES (1, 1, 0), (1, 2, 0), (2, 3, 0), (2, 4, 0), (2, 6, 0), (1, 6, 0), (1, 7, 0);
        INSERT INTO attachment VALUES
          (1, 'A1', \(t1), '\(heic)', 'public.heic', 'image/heic', 5, 0, 'IMG_1.HEIC', 5000, 0, 0),
          (2, 'A2', \(t2), NULL, 'com.apple.quicktime-movie', 'video/quicktime', 0, 1, 'big.mov', 5000, 0, 0),
          (3, 'A3', \(t1), '\(sticker)', 'public.png', 'image/png', 5, 0, 'sticker.png', 100, 1, 0),
          (4, 'A4', \(t1), '~/Library/Messages/Attachments/gone/x.pluginPayloadAttachment', 'dyn.age81a5dzq7y066dbtf0g82peqf4hk2pdrb00n5xy', NULL, 5, 0, NULL, 40, 0, 1),
          (5, 'A5', \(t1), '/nonexistent/orphan.jpg', 'public.jpeg', 'image/jpeg', 5, 0, 'orphan.jpg', 77, 0, 0),
          (6, 'A6', \(t2), '\(shared)', 'com.apple.quicktime-movie', 'video/quicktime', 5, 0, 'clip.mov', 9000, 0, 0),
          (7, 'A7', \(t1), '\("~/Library/Messages/Attachments/aa/04/GUID-7/Caf\u{00E9}.jpg")', 'public.jpeg', 'image/jpeg', 5, 0, 'Café.jpg', 700, 0, 0);
        INSERT INTO message_attachment_join VALUES (1, 1), (2, 2), (3, 3), (4, 4), (6, 6), (7, 7);
        """)
    _ = nfd
    return f
}

@Test func scansAttachmentsAndConversations() throws {
    let f = try makeChatFixture()
    defer { f.remove() }
    let result = try MessagesScanner(databaseURL: f.db, homeDirectory: f.home.path).run()
    let a = Dictionary(uniqueKeysWithValues: result.attachments.map { ($0.rowID, $0) })

    #expect(result.attachments.count == 7)
    #expect(result.messageCount == 6)
    #expect(result.maxAttachmentRowID == 7)

    // Live Photo: total_bytes covers .heic + .mov; the .mov is measured as its Live Photo video.
    #expect(a[1]!.kind == .image)
    #expect(a[1]!.isOnDisk && a[1]!.fileBytes == 2_000 && a[1]!.livePhotoVideoBytes == 3_000)
    #expect(a[1]!.extraLocalBytes == 1_050)
    #expect(a[1]!.bytes == 5_000)
    #expect(a[1]!.senderHandle == "+15551234567" && !a[1]!.isFromMe)
    #expect(a[1]!.path == f.home.path + "/Library/Messages/Attachments/ab/01/GUID-1/IMG_1.HEIC")
    #expect(a[1]!.date == Date(timeIntervalSinceReferenceDate: 700_000_000))

    // Never downloaded: no filename, keeps total_bytes.
    #expect(a[2]!.path == nil && !a[2]!.isOnDisk && a[2]!.bytes == 5_000)
    #expect(a[2]!.isFromMe && a[2]!.senderHandle == nil && a[2]!.kind == .video)

    #expect(a[3]!.kind == .sticker)
    #expect(a[4]!.kind == .linkPreview && !a[4]!.isOnDisk && a[4]!.bytes == 40)

    // Orphan: no message, no chat.
    #expect(a[5]!.chatRowID == nil && a[5]!.bytes == 77)
    // In two chats → lowest chat ROWID. The copy next to a video is extra local, not counted.
    #expect(a[6]!.chatRowID == 1)
    #expect(a[6]!.bytes == 9_000 && a[6]!.livePhotoVideoBytes == 0 && a[6]!.extraLocalBytes == 9_000)
    // NFC name in chat.db, NFD on disk: same file, not counted twice as a sibling.
    #expect(a[7]!.isOnDisk && a[7]!.fileBytes == 700 && a[7]!.livePhotoVideoBytes == 0 && a[7]!.extraLocalBytes == 0)

    let chats = Dictionary(uniqueKeysWithValues: result.conversations.map { ($0.rowID, $0) })
    let one = chats[1]!, family = chats[2]!
    #expect(!one.isGroup && one.displayName == nil && one.participants == ["+15551234567"])
    #expect(family.isGroup && family.displayName == "Family" && family.participants == ["ann@example.com", "+447700900123"])
    #expect(one.totals.count == 4)                               // A1, A2, A6, A7
    #expect(one.totals.bytes == 5_000 + 5_000 + 9_000 + 700)
    #expect(one.totals.bytesOnDisk == 5_000 + 9_000 + 700)
    #expect(one.totals.livePhotoVideoBytes == 3_000)
    #expect(one.totals.extraLocalBytes == 1_050 + 9_000)
    #expect(one.totals.bytesFromMe == 5_000)
    #expect(one.totals.bytesByKind[.video] == 14_000)
    #expect(one.totals.firstDate == Date(timeIntervalSinceReferenceDate: 700_000_000))
    #expect(one.totals.lastDate == Date(timeIntervalSinceReferenceDate: 710_000_000))
    #expect(family.totals.count == 2)                            // A3 sticker, A4 link preview
    #expect(result.unassigned.count == 1 && result.unassigned.bytes == 77)
}

@Test func measuredSizeOnlyWhenTotalBytesIsZero() {
    func rec(reported: Int64, file: Int64?, live: Int64) -> AttachmentRecord {
        AttachmentRecord(rowID: 1, guid: "g", chatRowID: nil, senderHandle: nil, isFromMe: false, date: nil,
                         mimeType: "image/heic", uti: nil, transferName: nil, kind: .image, path: nil,
                         isOnDisk: file != nil, reportedBytes: reported, fileBytes: file,
                         livePhotoVideoBytes: live, extraLocalBytes: 99)
    }
    #expect(rec(reported: 5_000, file: 2_000, live: 3_000).bytes == 5_000)
    #expect(rec(reported: 0, file: 2_000, live: 3_000).bytes == 5_000)
    #expect(rec(reported: 0, file: nil, live: 0).bytes == 0)
}

@Test func reportsMissingDatabase() throws {
    let scanner = MessagesScanner(databaseURL: URL(fileURLWithPath: "/nonexistent/chat.db"), homeDirectory: "/tmp")
    #expect(throws: MessagesScanner.ScanError.noMessagesDatabase) { try scanner.run() }
}

@Test func streamEndsWithFinished() async throws {
    let f = try makeChatFixture()
    defer { f.remove() }
    var sawFinished = false
    for try await e in MessagesScanner(databaseURL: f.db, homeDirectory: f.home.path).scan() {
        if case .finished(let r) = e { sawFinished = true; #expect(r.attachments.count == 7) }
    }
    #expect(sawFinished)
}

@Test func siblingsIgnoredInCrowdedFolders() throws {
    let dir = FileManager.default.temporaryDirectory.appending(path: "reclaim-sz-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for i in 0...AttachmentSizer.maxEntriesInAttachmentFolder {
        try Data(count: 10).write(to: dir.appending(path: "f\(i)"))
    }
    let sizes = AttachmentSizer.measure([1: dir.appending(path: "f0").path])
    #expect(sizes[1] == .init(fileBytes: 10))
}

@Test func classifiesKinds() {
    #expect(AttachmentRecord.kind(mimeType: "IMAGE/JPEG", uti: nil, isSticker: false, isHidden: false) == .image)
    #expect(AttachmentRecord.kind(mimeType: "image/png", uti: nil, isSticker: true, isHidden: false) == .sticker)
    #expect(AttachmentRecord.kind(mimeType: "audio/amr", uti: nil, isSticker: false, isHidden: false) == .audio)
    #expect(AttachmentRecord.kind(mimeType: "application/pdf", uti: nil, isSticker: false, isHidden: false) == .other)
    #expect(AttachmentRecord.kind(mimeType: nil, uti: "dyn.abc", isSticker: false, isHidden: false) == .linkPreview)
    #expect(AttachmentRecord.kind(mimeType: nil, uti: "com.apple.pkpass", isSticker: false, isHidden: true) == .linkPreview)
    #expect(AttachmentRecord.kind(mimeType: nil, uti: "com.apple.private.live-photo-bundle", isSticker: false, isHidden: false) == .image)
    #expect(AttachmentRecord.kind(mimeType: nil, uti: "com.apple.pkpass", isSticker: false, isHidden: false) == .other)
}
