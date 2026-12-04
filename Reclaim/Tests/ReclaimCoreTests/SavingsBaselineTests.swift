import Foundation
import Testing
@testable import ReclaimCore

@Suite struct SavingsBaselineTests {
    @Test func freedComparesBothFigures() {
        let b = SavingsBaseline(appleMessagesGB: 217, measuredBytes: 148_000_000_000)
        #expect(b.freed(appleNowGB: 205.5, measuredNow: 137_000_000_000) == .init(apple: 11_500_000_000, measured: 11_000_000_000))
        #expect(b.freed(appleNowGB: nil, measuredNow: 148_000_000_000).apple == nil)
        #expect(SavingsBaseline(appleMessagesGB: nil, measuredBytes: 1).freed(appleNowGB: 3, measuredNow: 1).apple == nil)
    }

    @Test func roundTrips() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "baseline-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let b = SavingsBaseline(takenAt: Date(timeIntervalSince1970: 1_800_000_000), appleMessagesGB: 217, measuredBytes: 5)
        try b.save(url)
        #expect(SavingsBaseline.load(url) == b)
    }
}
