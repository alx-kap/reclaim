import Foundation
import Testing
@testable import ReclaimCore

@Suite struct CleanupChecklistTests {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func att(_ row: Int64, chat: Int64, _ kind: AttachmentRecord.Kind, _ bytes: Int64, daysAgo: Double) -> AttachmentRecord {
        AttachmentRecord(rowID: row, guid: "g\(row)", chatRowID: chat, senderHandle: nil, isFromMe: false,
                         date: now.addingTimeInterval(-daysAgo * 86_400), mimeType: nil, uti: nil, transferName: nil,
                         kind: kind, path: nil, isOnDisk: true, reportedBytes: bytes, fileBytes: nil)
    }

    @Test func selectsTheSameItemsAsTriage() {
        let all = [att(1, chat: 1, .video, 50_000_000, daysAgo: 500), att(2, chat: 1, .image, 3_000_000, daysAgo: 1),
                   att(3, chat: 1, .video, 20_000_000, daysAgo: 1), att(4, chat: 2, .video, 90_000_000, daysAgo: 1)]
        let ids: (CleanupItem.Kind) -> [Int64] = { k in
            CleanupItem.attachments(for: k, chatRowID: 1, in: all, inPhotos: [2, 3], now: self.now).map(\.rowID)
        }
        #expect(ids(.inPhotos) == [2, 3])
        #expect(ids(.largeVideos) == [1])
        #expect(ids(.older) == [1])
    }

    @Test func progressFollowsRowsDisappearing() {
        let item = CleanupItem(chatRowID: 1, chatGUID: "c", kind: .inPhotos, attachments: ["a": 100, "b": 300])
        let before = item.progress(present: ["a", "b", "x"])
        #expect(before.remainingBytes == 400 && before.removedBytes == 0 && !before.isComplete)
        let half = item.progress(present: ["a"])
        #expect(half.removedBytes == 300 && half.remainingCount == 1)
        #expect(half.fraction == 0.75)
        #expect(item.progress(present: []).isComplete)
    }

    @Test func combinedCountsSharedAttachmentsOnce() {
        let a = CleanupItem(chatRowID: 1, chatGUID: "c", kind: .older, attachments: ["x": 100, "y": 50])
        let b = CleanupItem(chatRowID: 1, chatGUID: "c", kind: .inPhotos, attachments: ["x": 100])
        let p = CleanupItem.combined([a, b], present: ["y"])
        #expect(p.removedBytes == 100 && p.remainingBytes == 50)
    }

    @Test func storeRoundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "checklist-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CleanupStore(url: url)
        #expect(store.load().isEmpty)
        let items = [CleanupItem(chatRowID: 1, chatGUID: "c", kind: .older, attachments: ["a": 1], addedAt: now)]
        try store.save(items)
        #expect(store.load() == items)
    }
}
