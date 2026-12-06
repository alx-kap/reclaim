import Testing
@testable import ReclaimCore

@Suite struct ICloudQuotaTests {
    @Test func parsesRemainingBytes() {
        #expect(ICloudQuota.parse("1160571429980 bytes of quota remaining in personal account\n") == 1_160_571_429_980)
        #expect(ICloudQuota.parse("warning: something\n0 bytes of quota remaining in personal account") == 0)
    }

    @Test func rejectsOtherOutput() {
        #expect(ICloudQuota.parse("") == nil)
        #expect(ICloudQuota.parse("error: not signed in to iCloud") == nil)
        #expect(ICloudQuota.parse("12 bytes of something else") == nil)
        #expect(ICloudQuota.parse("-5 bytes of quota remaining in personal account") == nil)
    }
}
