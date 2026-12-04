import Foundation
import Testing
@testable import ReclaimCore

@Suite struct ConversationTriageTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func att(_ row: Int64, chat: Int64?, _ kind: AttachmentRecord.Kind, _ bytes: Int64, daysAgo: Double, onDisk: Bool = true) -> AttachmentRecord {
        AttachmentRecord(rowID: row, guid: "g\(row)", chatRowID: chat, senderHandle: nil, isFromMe: false,
                         date: now.addingTimeInterval(-daysAgo * 86_400), mimeType: nil, uti: nil, transferName: nil,
                         kind: kind, path: nil, isOnDisk: onDisk, reportedBytes: bytes, fileBytes: nil)
    }

    @Test func ranksByWhatCanBeFreedAndKeepsSuggestionsSeparate() {
        let atts = [
            // chat 1: big but nothing to free
            att(1, chat: 1, .image, 900_000_000, daysAgo: 10),
            // chat 2: one old large video (not in Photos) and one photo in Photos
            att(2, chat: 2, .video, 50_000_000, daysAgo: 500),
            att(3, chat: 2, .image, 3_000_000, daysAgo: 20),
            att(4, chat: 2, .video, 5_000_000, daysAgo: 20, onDisk: false),
            // no chat: ignored
            att(5, chat: nil, .video, 99_000_000, daysAgo: 1),
        ]
        let t = ConversationTriage.make(attachments: atts, inPhotos: [3], now: now)
        #expect(t.map(\.chatRowID) == [2, 1])
        let two = t[0]
        #expect(two.totalBytes == 58_000_000)
        #expect(two.canFree == 53_000_000)
        #expect(two.notOnMacBytes == 5_000_000)
        #expect(two.suggestions.map(\.kind) == [.largeVideos, .older, .inPhotos])
        #expect(two.suggestions.first { $0.kind == .older }?.bytes == 50_000_000)
        #expect(t[1].suggestions.isEmpty)
    }

    @Test func aLargeVideoInPhotosCountsOnceAsInPhotos() {
        let t = ConversationTriage.make(attachments: [att(1, chat: 7, .video, 40_000_000, daysAgo: 2)], inPhotos: [1], now: now)
        #expect(t[0].canFree == 40_000_000)
        #expect(t[0].suggestions.map(\.kind) == [.inPhotos])
    }
}
