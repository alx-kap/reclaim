import Foundation
import Testing
@testable import ReclaimCore

@Suite struct KeepMessagesTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func att(_ row: Int64, _ bytes: Int64, daysAgo: Double, onDisk: Bool = true) -> AttachmentRecord {
        AttachmentRecord(rowID: row, guid: "g\(row)", chatRowID: 1, senderHandle: nil, isFromMe: false,
                         date: now.addingTimeInterval(-daysAgo * 86_400), mimeType: nil, uti: nil, transferName: nil,
                         kind: .image, path: nil, isOnDisk: onDisk, reportedBytes: bytes, fileBytes: nil)
    }

    @Test func countsWhatIsOlderThanThePeriod() {
        let atts = [att(1, 100, daysAgo: 400), att(2, 50, daysAgo: 40, onDisk: false), att(3, 7, daysAgo: 2)]
        let today = KeepMessages.day(now)
        let days = [today - 500: 10, today - 40: 4, today - 2: 1, today: 3]
        let year = KeepMessages.estimate(.oneYear, now: now, attachments: atts, messageDayCounts: days, inPhotos: [1])
        #expect(year == .init(messages: 10, attachments: 1, bytes: 100, bytesInPhotos: 100, bytesNotOnMac: 0))
        let month = KeepMessages.estimate(.thirtyDays, now: now, attachments: atts, messageDayCounts: days, inPhotos: [1])
        #expect(month == .init(messages: 14, attachments: 2, bytes: 150, bytesInPhotos: 100, bytesNotOnMac: 50))
    }
}
