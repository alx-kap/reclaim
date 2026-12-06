import Foundation

/// The person's decision on one item in quick triage (M5 step 2).
public enum TriageMark: String, Sendable, Codable, Equatable {
    case keep, delete, later
}

/// What one triage session goes through: a clutter category.
public enum TriageDeck: Hashable, Sendable, Codable, Identifiable {
    case category(ClutterCategory)

    public var id: String {
        switch self { case .category(let c): "category-\(c.rawValue)" }
    }

    public var title: String {
        switch self { case .category(let c): c.title }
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
