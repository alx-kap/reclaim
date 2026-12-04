import Foundation

/// Messages' chat.db stores dates as time since 2001-01-01 (Apple reference date).
/// Older databases use seconds; since macOS 10.13 they use nanoseconds.
public enum AppleDate {
    /// Values above this are treated as nanoseconds (1e11 seconds would be year ~5170).
    static let nanosecondThreshold: Int64 = 100_000_000_000

    public static func date(fromChatDB value: Int64) -> Date? {
        guard value != 0 else { return nil }
        let seconds = value > nanosecondThreshold ? Double(value) / 1_000_000_000 : Double(value)
        return Date(timeIntervalSinceReferenceDate: seconds)
    }
}
