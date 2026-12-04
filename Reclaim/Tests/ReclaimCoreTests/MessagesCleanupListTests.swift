import Foundation
import Testing
@testable import ReclaimCore

@Suite struct MessagesCleanupListTests {
    func att(_ row: Int64, _ name: String, _ bytes: Int64, onDisk: Bool = true) -> AttachmentRecord {
        AttachmentRecord(rowID: row, guid: "g\(row)", chatRowID: 1, senderHandle: nil, isFromMe: true, date: nil,
                         mimeType: nil, uti: nil, transferName: nil, kind: .video, path: "/x/\(row)/\(name)",
                         isOnDisk: onDisk, reportedBytes: bytes, fileBytes: bytes)
    }

    @Test func mirrorsTheSettingsListAndMarksRows() {
        let atts = [
            att(1, "A.MOV", 900_000_000),                // in Photos
            att(2, "B.MOV", 800_000_000),                // only in Messages
            att(3, "C.MOV", 700_000_000), att(4, "C.MOV", 700_000_000),  // same name+size, one in Photos
            att(5, "D.MOV", 600_000_000), att(6, "D.MOV", 600_000_000),  // same name+size, both in Photos
            att(7, "E.MOV", 999_000_000, onDisk: false), // not on this Mac: not listed
            att(8, "F.MOV", 500_000_000),                // deleted since the scan
        ]
        let rows = MessagesCleanupList.rows(attachments: atts, inPhotos: [1, 3, 5, 6], gone: ["g8"], limit: 5)
        #expect(rows.map(\.attachment.rowID) == [1, 2, 4, 3, 6])
        #expect(rows.map(\.status) == [.safe, .keep, .unsure, .unsure, .safe])
        #expect(rows[0].size == "900 MB")
        let t = MessagesCleanupList.safeTotals(attachments: atts, inPhotos: [1, 3, 5, 6, 8], gone: ["g8"])
        #expect(t.count == 4 && t.bytes == 2_800_000_000)
    }

    @Test func presenceSeesRowsInTheDatabase() throws {
        let f = try makeChatFixture()
        defer { f.remove() }
        #expect(try MessagesPresence.present(["A1", "A6", "gone"], database: f.db) == ["A1", "A6"])
    }
}
