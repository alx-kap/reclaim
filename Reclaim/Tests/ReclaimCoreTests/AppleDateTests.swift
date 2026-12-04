import Foundation
import Testing
@testable import ReclaimCore

@Test func zeroIsNil() {
    #expect(AppleDate.date(fromChatDB: 0) == nil)
}

@Test func secondsAndNanosecondsAgree() {
    let seconds: Int64 = 700_000_000 // 2023-03-07
    let fromSeconds = AppleDate.date(fromChatDB: seconds)
    let fromNanos = AppleDate.date(fromChatDB: seconds * 1_000_000_000)
    #expect(fromSeconds == fromNanos)
    #expect(fromSeconds == Date(timeIntervalSinceReferenceDate: 700_000_000))
}
