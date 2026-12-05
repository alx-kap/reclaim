import Foundation

/// The History screen's video entries: finished replacements (original removed) grouped by day.
public enum ReplaceHistory {
    public struct Day: Sendable, Equatable, Identifiable {
        public var day: Date
        public var count: Int
        public var savedBytes: Int64
        /// Latest removal that day; originals stay in Recently Deleted for 30 days after it.
        public var lastRemoved: Date
        public var id: Date { day }
    }

    /// Newest day first. Only `done` items count: anything earlier still has its original.
    public static func days(_ items: [ReplaceJournal.Item], calendar: Calendar = .current) -> [Day] {
        let done = items.filter { $0.state == .done }
        let grouped = Dictionary(grouping: done) { calendar.startOfDay(for: $0.updated) }
        return grouped.map { day, list in
            Day(day: day, count: list.count,
                savedBytes: list.reduce(0) { $0 + max(0, ($1.snapshot?.originalBytes ?? 0) - ($1.outputBytes ?? 0)) },
                lastRemoved: list.map(\.updated).max() ?? day)
        }
        .sorted { $0.day > $1.day }
    }
}
