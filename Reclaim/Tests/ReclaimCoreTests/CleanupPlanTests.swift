import Foundation
import Testing
@testable import ReclaimCore

@Suite struct CleanupPlanTests {
    func att(_ row: Int64, chat: Int64?, _ kind: AttachmentRecord.Kind, _ bytes: Int64, onDisk: Bool = true) -> AttachmentRecord {
        AttachmentRecord(rowID: row, guid: "g\(row)", chatRowID: chat, senderHandle: nil, isFromMe: false, date: nil,
                         mimeType: nil, uti: nil, transferName: nil, kind: kind, path: nil, isOnDisk: onDisk,
                         reportedBytes: bytes, fileBytes: nil)
    }

    @Test func offersInPhotosSelectedAndLargeVideosNot() {
        let plan = CleanupPlan.make(attachments: [
            att(1, chat: 1, .image, 3_000_000),               // in Photos
            att(2, chat: 1, .video, 50_000_000),              // large, not in Photos
            att(3, chat: 1, .video, 5_000_000),               // small video: left out
            att(4, chat: 2, .video, 80_000_000, onDisk: false), // not on this Mac: left out
            att(5, chat: 2, .video, 90_000_000),              // in Photos
            att(6, chat: nil, .image, 1, onDisk: true),       // no chat
        ], inPhotos: [1, 5, 6])
        #expect(plan.groups.map(\.chatRowID) == [2, 1])
        #expect(plan.groups[1].entries.map(\.id) == ["g2", "g1"])
        #expect(plan.defaultSelection == ["g1", "g5"])
        #expect(plan.inPhotos == (2, 93_000_000))
        #expect(plan.notInPhotos == (1, 50_000_000))
    }

    @Test func presenceSeesRowsInTheDatabase() throws {
        let f = try makeChatFixture()
        defer { f.remove() }
        #expect(try MessagesPresence.present(["A1", "A6", "gone"], database: f.db) == ["A1", "A6"])
        #expect(!MessagesPresence.signature(database: f.db).hasPrefix("-1@"))
    }
}
