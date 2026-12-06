import Foundation

/// The person's decision on one item in quick triage (M5 step 2).
public enum TriageMark: String, Sendable, Codable, Equatable {
    case keep, delete, later
}

/// What one triage session goes through.
public enum TriageDeck: Hashable, Sendable, Codable, Identifiable {
    case category(ClutterCategory)
    /// Everything from one month (year, month 1–12).
    case month(Int, Int)
    /// Everything taken on today's date in earlier years.
    case onThisDay

    public var id: String {
        switch self {
        case .category(let c): "category-\(c.rawValue)"
        case .month(let y, let m): "month-\(y)-\(m)"
        case .onThisDay: "on-this-day"
        }
    }

    public var title: String {
        switch self {
        case .category(let c): c.title
        case .month(let y, let m):
            DateComponents(calendar: .current, year: y, month: m, day: 1).date?
                .formatted(.dateTime.month(.wide).year()) ?? "\(m)/\(y)"
        case .onThisDay: "On This Day"
        }
    }

    /// The deck's items in review order: categories as sorted, months and On This Day oldest first.
    public func items(assets: [AssetRecord], categories: [ClutterCategory: [AssetRecord]],
                      today: Date = Date(), calendar: Calendar = .current) -> [AssetRecord] {
        switch self {
        case .category(let c):
            return categories[c] ?? []
        case .month(let y, let m):
            return Self.chronological(assets.filter { a in
                guard Self.isReviewable(a), let d = a.creationDate else { return false }
                let c = calendar.dateComponents([.year, .month], from: d)
                return c.year == y && c.month == m
            })
        case .onThisDay:
            let t = calendar.dateComponents([.year, .month, .day], from: today)
            return Self.chronological(assets.filter { a in
                guard Self.isReviewable(a), let d = a.creationDate else { return false }
                let c = calendar.dateComponents([.year, .month, .day], from: d)
                return c.month == t.month && c.day == t.day && c.year != t.year
            })
        }
    }

    /// Months and On This Day show everything the person owns except hidden items.
    static func isReviewable(_ a: AssetRecord) -> Bool {
        a.source == .userLibrary && !a.isHidden && (a.mediaKind == .image || a.mediaKind == .video)
    }

    static func chronological(_ xs: [AssetRecord]) -> [AssetRecord] {
        xs.sorted { ($0.creationDate ?? .distantPast, $0.localIdentifier) < ($1.creationDate ?? .distantPast, $1.localIdentifier) }
    }

    /// Months that have reviewable items, newest first, each with its items oldest first
    /// (the same items as `.month(y, m).items`, worked out in one pass).
    public static func months(_ assets: [AssetRecord], calendar: Calendar = .current) -> [(deck: TriageDeck, ids: [String])] {
        var byMonth: [Int: [AssetRecord]] = [:]
        for a in assets where isReviewable(a) {
            guard let d = a.creationDate else { continue }
            let c = calendar.dateComponents([.year, .month], from: d)
            byMonth[c.year! * 100 + c.month!, default: []].append(a)
        }
        return byMonth.sorted { $0.key > $1.key }.map { (TriageDeck.month($0.key / 100, $0.key % 100), chronological($0.value).map(\.localIdentifier)) }
    }
}

/// Triage decisions, persisted in ~/Library/Application Support/Reclaim/triage.json. Nothing is
/// deleted when an item is marked: deletion is a separate, confirmed batch (`TriageRemover`).
public struct TriageState: Sendable, Codable, Equatable {
    public private(set) var marks: [String: TriageMark] = [:]
    /// Most recent last; each entry is the item and the mark it had before (for Undo).
    private var history: [Change] = []
    static let historyLimit = 500

    struct Change: Sendable, Codable, Equatable {
        var id: String
        var previous: TriageMark?
    }

    public init() {}

    public func mark(of id: String) -> TriageMark? { marks[id] }

    public mutating func mark(_ id: String, _ mark: TriageMark) {
        guard marks[id] != mark else { return }
        history.append(Change(id: id, previous: marks[id]))
        if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
        marks[id] = mark
    }

    public var canUndo: Bool { !history.isEmpty }

    /// Takes back the last mark; returns the item it was on.
    @discardableResult
    public mutating func undo() -> String? {
        guard let last = history.popLast() else { return nil }
        marks[last.id] = last.previous
        return last.id
    }

    /// Clears a mark without an undo step (e.g. "keep" from the review list).
    public mutating func clear(_ ids: some Sequence<String>) {
        for id in ids { marks[id] = nil }
    }

    /// Items that are gone from the library: their marks and undo steps go too.
    public mutating func forget(_ ids: Set<String>) {
        for id in ids { marks[id] = nil }
        history.removeAll { ids.contains($0.id) }
    }

    /// The deck's items still to decide: undecided ones in order, then those marked Later.
    public func queue(_ ids: [String]) -> [String] {
        ids.filter { marks[$0] == nil } + ids.filter { marks[$0] == .later }
    }

    public func ids(marked mark: TriageMark) -> [String] {
        marks.filter { $0.value == mark }.map(\.key).sorted()
    }

    // MARK: Persistence

    public static var defaultURL: URL { ReclaimPaths.support.appending(path: "triage.json") }

    public static func load(from url: URL = defaultURL) -> TriageState {
        guard let data = try? Data(contentsOf: url), let s = try? JSONDecoder().decode(TriageState.self, from: data) else { return .init() }
        return s
    }

    public func save(to url: URL = defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
        try e.encode(self).write(to: url, options: .atomic)
    }
}
