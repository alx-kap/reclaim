import Testing
@testable import ReclaimCore

@Suite struct ICloudUsageTests {
    private let gb: Int64 = 1_000_000_000

    @Test func picksTheSmallestPlanThatHoldsEverything() {
        // 1.16 TB free + 430 GB Photos + 148 GB Messages = 1.74 TB → the 2 TB plan.
        let u = ICloudUsage.estimate(freeBytes: 1_160 * gb, photosBytes: 430 * gb, messagesBytes: 148 * gb)
        #expect(u?.planBytes == 2_000 * gb)
        #expect(u?.usedBytes == 840 * gb)
        #expect(u?.otherBytes == 262 * gb)
    }

    @Test func smallPlans() {
        #expect(ICloudUsage.estimate(freeBytes: 20 * gb, photosBytes: 20 * gb, messagesBytes: 5 * gb)?.planBytes == 50 * gb)
        #expect(ICloudUsage.estimate(freeBytes: 1 * gb, photosBytes: 2 * gb, messagesBytes: 1 * gb)?.planBytes == 5 * gb)
    }

    @Test func otherNeverGoesNegative() {
        // Measured more than the plan says is used (e.g. Photos not all in iCloud).
        let u = ICloudUsage.estimate(freeBytes: 100 * gb, photosBytes: 80 * gb, messagesBytes: 50 * gb, knownPlanBytes: 200 * gb)
        #expect(u?.usedBytes == 100 * gb)
        #expect(u?.otherBytes == 0)
    }

    @Test func noAnswerWhenNothingFits() {
        #expect(ICloudUsage.estimate(freeBytes: 20_000 * gb, photosBytes: 0, messagesBytes: 0) == nil)
        #expect(ICloudUsage.estimate(freeBytes: 300 * gb, photosBytes: 0, messagesBytes: 0, knownPlanBytes: 200 * gb) == nil)
    }
}
