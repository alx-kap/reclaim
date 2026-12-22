import Foundation

/// The order videos are worked on, by original's id. The journal records what each item is;
/// this only decides what comes next, so losing it (quitting) costs nothing but the order.
public struct ReplaceQueue: Sendable, Equatable {
    /// Everything still to do, next first. While one is being worked on it is `current`.
    public private(set) var ids: [String] = []
    /// The video being worked on; always first, and it can't be reordered.
    public private(set) var current: String?

    public init() {}

    public var isEmpty: Bool { ids.isEmpty }
    /// What can be reordered: everything behind the current video.
    public var waiting: [String] { ids.filter { $0 != current } }

    /// Matches the queue to the journal's unfinished items: keeps the order of those already
    /// here, adds new ones at the end, drops the rest. The current video always stays.
    public mutating func sync(_ unfinished: [String]) {
        let wanted = Set(unfinished)
        ids.removeAll { !wanted.contains($0) && $0 != current }
        append(unfinished)
    }

    public mutating func append(_ new: [String]) {
        var seen = Set(ids)
        ids += new.filter { seen.insert($0).inserted }
    }

    /// Takes the next video as `current`; nil when there is nothing left.
    public mutating func startNext() -> String? {
        current = ids.first
        return current
    }

    /// The current video finished or was cancelled.
    public mutating func finishCurrent() {
        ids.removeAll { $0 == current }
        current = nil
    }

    /// Paused: the current video goes back to being the next one.
    public mutating func pause() { current = nil }

    /// Takes out a video that isn't being worked on.
    public mutating func remove(_ id: String) {
        guard id != current else { return }
        ids.removeAll { $0 == id }
    }

    /// Reorders `waiting`, with offsets as SwiftUI's `onMove` gives them.
    public mutating func moveWaiting(from source: IndexSet, to destination: Int) {
        let list = waiting
        let moved = source.filter { list.indices.contains($0) }.map { list[$0] }
        let before = list[..<min(max(destination, 0), list.count)].filter { !moved.contains($0) }
        let after = list[min(max(destination, 0), list.count)...].filter { !moved.contains($0) }
        ids = (current.map { [$0] } ?? []) + before + moved + after
    }

    /// Puts a waiting video right behind the current one.
    public mutating func moveToFront(_ id: String) {
        guard let i = waiting.firstIndex(of: id) else { return }
        moveWaiting(from: IndexSet(integer: i), to: 0)
    }
}
