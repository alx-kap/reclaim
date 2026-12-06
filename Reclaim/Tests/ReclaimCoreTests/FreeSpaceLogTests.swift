import Foundation
import Testing
@testable import ReclaimCore

@Suite struct FreeSpaceLogTests {
    let day: TimeInterval = 86_400
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let gb: Int64 = 1_000_000_000

    @Test func oneNotePerDayAndGainFromFirst() {
        var log = FreeSpaceLog()
        log.note(1_160 * gb, on: t0)
        #expect(log.gainBytes == nil)
        log.note(1_161 * gb, on: t0.addingTimeInterval(60))        // same day: replaces
        #expect(log.entries.count == 1 && log.latest?.freeBytes == 1_161 * gb)
        log.note(1_180 * gb, on: t0.addingTimeInterval(9 * day))
        log.note(1_170 * gb, on: t0.addingTimeInterval(3 * day))   // out of order: sorted in
        #expect(log.entries.map(\.freeBytes) == [1_161 * gb, 1_170 * gb, 1_180 * gb])
        #expect(log.gainBytes == 19 * gb)
    }

    @Test func gainCanBeNegative() {
        var log = FreeSpaceLog()
        log.note(1_000 * gb, on: t0)
        log.note(990 * gb, on: t0.addingTimeInterval(2 * day))
        #expect(log.gainBytes == -10 * gb)
    }

    @Test func roundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "free-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var log = FreeSpaceLog(); log.note(5 * gb, on: t0)
        try log.save(url)
        #expect(FreeSpaceLog.load(url) == log)
    }
}
