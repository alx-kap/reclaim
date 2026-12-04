import Foundation

/// Apple's "Messages" figure from System Settings → Apple Account → iCloud, typed in by the user
/// over time. It's the only reliable measure of iCloud space freed: deletions can take days to
/// weeks to show there (docs/research/messages-photos.md). Stored at
/// ~/Library/Application Support/Reclaim/messages-icloud.json.
public struct ICloudReadings: Codable, Sendable, Equatable {
    public struct Reading: Codable, Sendable, Equatable, Identifiable {
        public var date: Date
        public var gb: Double
        public var id: Date { date }
        public init(date: Date, gb: Double) { self.date = date; self.gb = gb }
    }

    public var readings: [Reading] = []   // oldest first
    public init(readings: [Reading] = []) { self.readings = readings }

    /// Adds a reading; one per calendar day (a second one that day replaces the first).
    public mutating func add(_ gb: Double, on date: Date = Date(), calendar: Calendar = .current) {
        readings.removeAll { calendar.isDate($0.date, inSameDayAs: date) }
        readings.append(Reading(date: date, gb: gb))
        readings.sort { $0.date < $1.date }
    }

    public var first: Reading? { readings.first }
    public var latest: Reading? { readings.last }

    /// First reading minus the latest, in bytes (decimal GB, as Apple shows them).
    public var dropBytes: Int64? {
        guard let a = first, let b = latest, readings.count > 1 else { return nil }
        return Int64(((a.gb - b.gb) * 1e9).rounded())
    }

    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "messages-icloud.json") }

    public static func load(_ url: URL = defaultURL) -> ICloudReadings {
        guard let d = try? Data(contentsOf: url) else { return ICloudReadings() }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode(ICloudReadings.self, from: d)) ?? ICloudReadings()
    }

    public func save(_ url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = .prettyPrinted
        try enc.encode(self).write(to: url, options: .atomic)
    }
}
