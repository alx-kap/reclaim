import Foundation

/// M2 task 6: what Messages' own "Keep messages" setting (30 days / 1 year) would remove.
/// Information only: that setting deletes texts as well as attachments, on every device.
public enum KeepMessages {
    public enum Period: Int, Sendable, CaseIterable, Identifiable {
        case thirtyDays = 30, oneYear = 365
        public var id: Int { rawValue }
        public var title: String { self == .thirtyDays ? "30 days" : "1 year" }
    }

    public struct Estimate: Sendable, Equatable {
        public var messages: Int
        public var attachments: Int
        public var bytes: Int64
        /// Part of `bytes` already in the Photos library.
        public var bytesInPhotos: Int64
        /// Part of `bytes` not downloaded to this Mac.
        public var bytesNotOnMac: Int64
    }

    /// Days since 2001-01-01 UTC.
    public static func day(_ d: Date) -> Int { Int((d.timeIntervalSinceReferenceDate / 86_400).rounded(.down)) }

    public static func estimate(_ period: Period, now: Date = Date(), attachments: [AttachmentRecord],
                                messageDayCounts: [Int: Int], inPhotos: Set<Int64>) -> Estimate {
        let cutoff = now.addingTimeInterval(-Double(period.rawValue) * 86_400)
        let cutoffDay = day(cutoff)
        var e = Estimate(messages: 0, attachments: 0, bytes: 0, bytesInPhotos: 0, bytesNotOnMac: 0)
        // Day buckets: the cutoff day itself is split, so count it as kept (an undercount of < 1 day).
        e.messages = messageDayCounts.reduce(0) { $1.key < cutoffDay ? $0 + $1.value : $0 }
        for a in attachments {
            guard let d = a.date, d < cutoff else { continue }
            e.attachments += 1
            e.bytes += a.bytes
            if inPhotos.contains(a.rowID) { e.bytesInPhotos += a.bytes }
            if !a.isOnDisk { e.bytesNotOnMac += a.bytes }
        }
        return e
    }
}
