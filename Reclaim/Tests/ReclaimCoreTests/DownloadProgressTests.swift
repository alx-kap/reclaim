import Foundation
import Testing
@testable import ReclaimCore

private final class Sink: @unchecked Sendable {
    let lock = NSLock(); var values: [Double] = []
    func add(_ v: Double) { lock.lock(); values.append(v); lock.unlock() }
}

@Test func downloadProgressTakesTheLargerSourceAndNeverGoesBack() {
    let sink = Sink()
    let p = DownloadProgress(total: 1_000, step: 0.1) { sink.add($0) }
    p.cloud(0.3)                 // iCloud ahead
    p.received(100)              // bytes behind: no report
    p.received(400)              // bytes ahead now: 0.5
    p.cloud(0.4)                 // iCloud behind: no report
    p.received(10)               // under one step: no report
    p.received(490)              // complete
    #expect(sink.values == [0.3, 0.5, 1.0])
}

@Test func downloadProgressWithoutKnownSizeFollowsICloud() {
    let sink = Sink()
    let p = DownloadProgress(total: 0, step: 0.01) { sink.add($0) }
    p.received(5_000_000)        // reports 0: started, size unknown
    p.cloud(0.25)
    p.cloud(1)
    #expect(sink.values == [0, 0.25, 1.0])
}
