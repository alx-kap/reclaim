import Foundation
import Testing
@testable import ReclaimCore

private func item(_ id: Int64, _ state: ReplaceJournal.State, at: Date, original: Int64, output: Int64?) -> ReplaceJournal.Item {
    let snap = ReplaceJournal.Snapshot(creationDate: nil, latitude: nil, longitude: nil, altitude: nil, isFavorite: false,
                                       albumIDs: [], duration: 12, pixelWidth: 1920, pixelHeight: 1080,
                                       originalFilename: "IMG_\(id).MOV", originalBytes: original)
    return ReplaceJournal.Item(id: id, batch: "b", sourceID: "s\(id)", preset: "balanced", state: state, snapshot: snap,
                               outputBytes: output, newID: "n\(id)", note: nil, updated: at)
}

@Test func historyGroupsDoneItemsByDay() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "UTC")!
    let d1 = Date(timeIntervalSince1970: 1_796_400_000)          // one day
    let d1b = d1.addingTimeInterval(3_600)
    let d2 = d1.addingTimeInterval(-86_400 * 2)                  // two days earlier
    let items = [
        item(1, .done, at: d1, original: 30_000_000, output: 18_000_000),
        item(2, .done, at: d1b, original: 27_000_000, output: 9_000_000),
        item(3, .assetVerified, at: d1, original: 50_000_000, output: 10_000_000),   // original not removed yet
        item(4, .done, at: d2, original: 100_000_000, output: 40_000_000),
    ]
    let days = ReplaceHistory.days(items, calendar: cal)
    #expect(days.count == 2)
    #expect(days[0].count == 2)
    #expect(days[0].savedBytes == 30_000_000)
    #expect(days[0].lastRemoved == d1b)
    #expect(days[1].savedBytes == 60_000_000)
}
