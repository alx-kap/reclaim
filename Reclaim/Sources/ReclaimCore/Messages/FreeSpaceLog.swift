import Foundation

/// iCloud free space (`ICloudQuota`) noted each day Reclaim runs, so the gain since the first
/// note is measured by the Mac instead of typed in. Deletions can take days to weeks to show in
/// iCloud (docs/research/messages-photos.md), which is why it's a log and not one reading. It is
/// the whole account's free space, so photos taken in between count against it. Stored at
/// ~/Library/Application Support/Reclaim/free-space.json.
public struct FreeSpaceLog: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        public var date: Date
        public var freeBytes: Int64
        public var id: Date { date }
        public init(date: Date, freeBytes: Int64) { self.date = date; self.freeBytes = freeBytes }
    }

    public var entries: [Entry] = []   // oldest first
    public init(entries: [Entry] = []) { self.entries = entries }

    /// Notes today's free space; a later note on the same calendar day replaces the earlier one.
    public mutating func note(_ freeBytes: Int64, on date: Date = Date(), calendar: Calendar = .current) {
        entries.removeAll { calendar.isDate($0.date, inSameDayAs: date) }
        entries.append(Entry(date: date, freeBytes: freeBytes))
        entries.sort { $0.date < $1.date }
    }

    public var first: Entry? { entries.first }
    public var latest: Entry? { entries.last }

    /// Free space now minus free space at the first note; nil with fewer than two days of notes.
    public var gainBytes: Int64? {
        guard let a = first, let b = latest, entries.count > 1 else { return nil }
        return b.freeBytes - a.freeBytes
    }

    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "free-space.json") }

    public static func load(_ url: URL = defaultURL) -> FreeSpaceLog {
        guard let d = try? Data(contentsOf: url) else { return FreeSpaceLog() }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(FreeSpaceLog.self, from: d)) ?? FreeSpaceLog()
    }

    public func save(_ url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = .prettyPrinted
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
