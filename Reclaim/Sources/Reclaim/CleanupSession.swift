import Foundation
import Observation
import ReclaimCore

/// Clean Up Messages: find → review → save (if needed) → remove → done. Reclaim never deletes
/// from Messages' database; removal happens in Messages, and Reclaim watches chat.db to tick
/// items off as they disappear. The queue is saved, so quitting doesn't lose progress.
@MainActor @Observable
final class CleanupSession {
    enum Step: Int, Comparable { case find, review, save, remove, done
        static func < (a: Step, b: Step) -> Bool { a.rawValue < b.rawValue }
    }

    var step: Step = .find
    var plan: CleanupPlan?
    var selection: Set<String> = []
    /// One item per conversation, in removal order (persisted).
    private(set) var queue: [CleanupItem] = []
    /// Guids still in Messages, from the live watcher (nil until the first check).
    private(set) var present: Set<String>?
    var saved = false
    private var watcher: Task<Void, Never>?
    private let store = CleanupStore()

    init() {
        queue = store.load().filter { $0.kind == .selected }
        if !queue.isEmpty { step = queue.allSatisfy { $0.doneAt != nil } ? .done : .remove }
    }

    // MARK: Plan and selection

    func prepare(_ model: AuditModel) {
        guard let atts = model.messages?.attachments else { return }
        plan = CleanupPlan.make(attachments: atts, inPhotos: Set(model.photoMatches.keys))
        selection = plan?.defaultSelection ?? []
    }

    private var entries: [String: CleanupPlan.Entry] {
        Dictionary(uniqueKeysWithValues: (plan?.groups ?? []).flatMap(\.entries).map { ($0.id, $0) })
    }

    var selectedTotals: (count: Int, bytes: Int64, conversations: Int) {
        let es = entries
        let chosen = selection.compactMap { es[$0] }
        return (chosen.count, chosen.reduce(0) { $0 + $1.attachment.bytes }, Set(chosen.compactMap(\.attachment.chatRowID)).count)
    }

    /// Selected items that aren't in Photos: they need saving first.
    var needsSaving: [CleanupPlan.Entry] { selection.compactMap { entries[$0] }.filter { !$0.inPhotos } }

    func toggle(_ id: String) { if selection.contains(id) { selection.remove(id) } else { selection.insert(id) } }

    func setGroup(_ g: CleanupPlan.Group, selected: Bool) {
        for e in g.entries { if selected { selection.insert(e.id) } else { selection.remove(e.id) } }
    }

    func selectedCount(_ g: CleanupPlan.Group) -> Int { g.entries.filter { selection.contains($0.id) }.count }

    func continueFromReview(_ model: AuditModel) {
        if needsSaving.isEmpty || saved { beginRemoval(model) } else { step = .save }
    }

    // MARK: Removal

    /// Turns the selection into the removal queue, one conversation at a time, largest first.
    func beginRemoval(_ model: AuditModel) {
        let es = entries
        var byChat: [Int64: [String: Int64]] = [:]
        for id in selection { if let e = es[id], let c = e.attachment.chatRowID { byChat[c, default: [:]][id] = e.attachment.bytes } }
        queue = byChat.map { CleanupItem(chatRowID: $0.key, chatGUID: "", kind: .selected, attachments: $0.value) }
            .sorted { $0.plannedBytes > $1.plannedBytes }
        save()
        if model.savingsBaseline == nil { model.setBaselineNow() }
        present = nil
        step = .remove
        stopWatching()
        watch()
    }

    /// Starts the live watcher (idempotent).
    func watch() {
        guard watcher == nil, step == .remove else { return }
        let guids = Set(queue.flatMap(\.attachments.keys))
        watcher = Task { [weak self] in
            for await now in MessagesPresence.watch(guids) {
                self?.update(present: now)
            }
        }
    }

    func stopWatching() { watcher?.cancel(); watcher = nil }

    private func update(present now: Set<String>) {
        present = now
        var changed = false
        for i in queue.indices where queue[i].doneAt == nil && queue[i].progress(present: now).isComplete {
            queue[i].doneAt = Date(); changed = true
        }
        if changed { save() }
        if queue.allSatisfy({ $0.doneAt != nil }) { stopWatching(); step = .done }
    }

    var current: CleanupItem? { queue.first { $0.doneAt == nil } }
    var upNext: [CleanupItem] { Array(queue.filter { $0.doneAt == nil }.dropFirst()) }

    func progress(_ item: CleanupItem) -> CleanupItem.Progress {
        item.progress(present: present ?? Set(item.attachments.keys))
    }

    var overall: CleanupItem.Progress { CleanupItem.combined(queue, present: present ?? Set(queue.flatMap(\.attachments.keys))) }

    /// Moves a conversation to the end of the queue.
    func skip(_ item: CleanupItem) {
        guard let i = queue.firstIndex(of: item) else { return }
        queue.append(queue.remove(at: i)); save()
    }

    /// Ends the run (what's left stays in Messages).
    func finish() {
        for i in queue.indices where queue[i].doneAt == nil { queue[i].doneAt = Date() }
        save(); stopWatching(); step = .done
    }

    func startOver(_ model: AuditModel) {
        stopWatching()
        queue = []; save(); present = nil; saved = false
        prepare(model)
        step = .find
    }

    private func save() { try? store.save(queue) }
}
