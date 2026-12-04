import Foundation
import Testing
@testable import ReclaimCore

@Suite struct ICloudReadingsTests {
    let day: TimeInterval = 86_400
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func oneReadingPerDayAndDropFromFirst() {
        var r = ICloudReadings()
        r.add(217, on: t0)
        #expect(r.dropBytes == nil)
        r.add(216.5, on: t0.addingTimeInterval(60))          // same day: replaces
        #expect(r.readings.count == 1 && r.latest?.gb == 216.5)
        r.add(198.2, on: t0.addingTimeInterval(9 * day))
        r.add(205, on: t0.addingTimeInterval(3 * day))        // out of order: sorted in
        #expect(r.readings.map(\.gb) == [216.5, 205, 198.2])
        #expect(r.dropBytes == 18_300_000_000)
    }

    @Test func roundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "readings-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        var r = ICloudReadings(); r.add(217, on: t0)
        try r.save(url)
        #expect(ICloudReadings.load(url) == r)
    }
}
