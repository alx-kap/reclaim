import Foundation

/// M2 task 7, verify savings: a "before" point (Apple's Messages figure, typed in by the user,
/// and what Reclaim measured) to compare with now. Apple has no API for its figure.
/// Stored at ~/Library/Application Support/Reclaim/savings-baseline.json.
public struct SavingsBaseline: Codable, Sendable, Equatable {
    public var takenAt: Date
    /// Apple's Messages figure in GB (decimal), when the user entered one.
    public var appleMessagesGB: Double?
    /// Reclaim's measured Messages total, in bytes.
    public var measuredBytes: Int64

    public init(takenAt: Date = Date(), appleMessagesGB: Double?, measuredBytes: Int64) {
        self.takenAt = takenAt; self.appleMessagesGB = appleMessagesGB; self.measuredBytes = measuredBytes
    }

    public struct Freed: Sendable, Equatable {
        /// Apple's before − now, in bytes; nil until both figures are entered.
        public var apple: Int64?
        public var measured: Int64
    }

    public func freed(appleNowGB: Double?, measuredNow: Int64) -> Freed {
        let apple = appleMessagesGB.flatMap { b in appleNowGB.map { Int64(((b - $0) * 1e9).rounded()) } }
        return Freed(apple: apple, measured: measuredBytes - measuredNow)
    }

    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "savings-baseline.json") }

    public static func load(_ url: URL = defaultURL) -> SavingsBaseline? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try? dec.decode(SavingsBaseline.self, from: d)
    }

    public func save(_ url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
