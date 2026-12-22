import Foundation
import Testing
@testable import ReclaimCore

@Test func queueKeepsOrderWhenTheJournalChanges() {
    var q = ReplaceQueue()
    q.sync(["a", "b", "c"])
    q.moveToFront("c")
    #expect(q.ids == ["c", "a", "b"])
    #expect(q.startNext() == "c")
    q.sync(["a", "b", "d"])                 // c is being worked on, so it stays; d is new
    #expect(q.ids == ["c", "a", "b", "d"])
    q.finishCurrent()
    #expect(q.ids == ["a", "b", "d"] && q.current == nil)
}

@Test func queueNeverMovesOrRemovesTheCurrentVideo() {
    var q = ReplaceQueue()
    q.append(["a", "b", "c", "d", "b"])
    #expect(q.ids == ["a", "b", "c", "d"])
    _ = q.startNext()
    q.remove("a")
    q.moveToFront("a")
    #expect(q.ids.first == "a")
    q.moveWaiting(from: [0], to: 3)         // b to the end
    #expect(q.ids == ["a", "c", "d", "b"])
    q.moveWaiting(from: [2], to: 1)         // b between c and d
    #expect(q.ids == ["a", "c", "b", "d"])
    q.remove("b")
    #expect(q.waiting == ["c", "d"])
    q.pause()
    #expect(q.startNext() == "a")           // resumes where it stopped
}

private struct Fixture {
    let root = FileManager.default.temporaryDirectory.appending(path: "reclaim-cancel-\(UUID().uuidString)")
    let journal: ReplaceJournal
    let engine: ReplaceEngine
    init() throws {
        journal = try ReplaceJournal(url: root.appending(path: "journal.sqlite"))
        var options = ReplaceEngine.Options()
        options.workRoot = root.appending(path: "work/replace")
        engine = ReplaceEngine(journal: journal, registry: .init(url: root.appending(path: "test-set.json")), options: options)
    }
    /// A journal item in `state` with a downloaded original and a partial encode on disk.
    func item(_ state: ReplaceJournal.State, batch: String = "2026-12-21T10:00:00Z-ABCD") throws -> (ReplaceJournal.Item, URL) {
        let snap = ReplaceJournal.Snapshot(creationDate: nil, latitude: nil, longitude: nil, altitude: nil, isFavorite: false,
                                           albumIDs: [], duration: 1, pixelWidth: 1920, pixelHeight: 1080,
                                           originalFilename: "IMG_1.MOV", originalBytes: 4)
        let item = try journal.add(batch: batch, sourceID: "test-\(UUID().uuidString)", preset: "balanced", snapshot: snap)
        if state != .planned { try journal.update(item.id, to: state) }
        let dir = engine.workDir(item)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        for name in ["IMG_1.MOV", "out.mov"] { try Data([1, 2, 3, 4]).write(to: dir.appending(path: name)) }
        return (item, dir)
    }
    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}

@Test(arguments: [ReplaceJournal.State.planned, .downloaded, .transformed, .fileVerified])
func cancelDeletesTempFilesAndJournalsIt(_ state: ReplaceJournal.State) throws {
    let f = try Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let (item, dir) = try f.item(state)
    let (other, otherDir) = try f.item(.downloaded)
    #expect(try f.engine.cancel(itemID: item.id) == .cancelled)
    #expect(!f.exists(dir))
    #expect(f.exists(otherDir))                                   // the rest of the batch is untouched
    #expect(try f.journal.unfinished().map(\.id) == [other.id])
    try f.engine.cancel(itemID: other.id)
    #expect(!f.exists(otherDir.deletingLastPathComponent()))      // last one out removes the batch folder
}

@Test(arguments: [ReplaceJournal.State.assetVerified, .deleteRequested, .done, .reverted])
func cancelLeavesFinishedItemsAlone(_ state: ReplaceJournal.State) throws {
    let f = try Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let (item, _) = try f.item(state)
    #expect(try f.engine.cancel(itemID: item.id) == state)
    #expect(try f.journal.items().first?.state == state)
}

/// Stopping just before the new copy would be created must not create it or call it a failure.
@Test func cancelledRunStopsBeforeAddingToPhotos() async throws {
    let f = try Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let (item, dir) = try f.item(.fileVerified)
    let task = Task {
        while !Task.isCancelled { await Task.yield() }
        await f.engine.run(itemID: item.id)
    }
    task.cancel()
    await task.value
    #expect(try f.journal.items().first?.state == .fileVerified)  // resumable
    #expect(f.exists(dir))
}

@Test func sweepKeepsOnlyWhatCanBeResumed() throws {
    let f = try Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let work = f.root.appending(path: "work"), fm = FileManager.default
    let (_, paused) = try f.item(.downloaded, batch: "paused")
    let (_, cancelled) = try f.item(.cancelled, batch: "over")
    let old = ["chatdb-old", "preview/old"], recent = ["chatdb-new", "preview/new", "something-else"]
    for name in old + recent { try fm.createDirectory(at: work.appending(path: name), withIntermediateDirectories: true) }
    for name in old + ["something-else"] {
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3 * 86_400)], ofItemAtPath: work.appending(path: name).path)
    }
    try WorkCleaner.sweep(journal: f.journal, root: work)
    #expect(f.exists(paused) && !f.exists(cancelled) && !f.exists(cancelled.deletingLastPathComponent()))
    for name in old { #expect(!f.exists(work.appending(path: name))) }
    for name in recent { #expect(f.exists(work.appending(path: name))) }
}

@Test func failedSnapshotLeavesNoFolder() throws {
    let parent = FileManager.default.temporaryDirectory.appending(path: "reclaim-snap-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: parent) }
    #expect(throws: (any Error).self) {
        try ChatDBSnapshot.make(from: parent.appending(path: "missing/chat.db"), in: parent)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: parent.path).isEmpty)
}

private final class Canceller: @unchecked Sendable {
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    private var requested = false
    var wasRequested: Bool { lock.withLock { requested } }
    func set(_ t: Task<Void, Never>) { lock.withLock { task = t; if requested { t.cancel() } } }
    func cancel() { lock.withLock { requested = true; task?.cancel() } }
}

/// A real encode, stopped partway and during the file check: resumable, not failed, and
/// cancelling it then leaves nothing on disk.
@Test(arguments: [ReplaceEngine.Progress.Phase.encoding, .checkingFile])
func cancellingARealEncodeCleansUp(_ phase: ReplaceEngine.Progress.Phase) async throws {
    let f = try Fixture()
    defer { try? FileManager.default.removeItem(at: f.root) }
    let (item, dir) = try f.item(.downloaded)
    try FileManager.default.removeItem(at: dir.appending(path: "IMG_1.MOV"))
    try await VideoFixtures.make(at: dir.appending(path: "IMG_1.MOV"), seconds: 4)
    let canceller = Canceller()
    let task = Task { await f.engine.run(itemID: item.id) { if $0.phase == phase { canceller.cancel() } } }
    canceller.set(task)
    await task.value
    #expect(canceller.wasRequested)
    let state = try #require(try f.journal.items().first?.state)
    #expect(state.isBeforeCreate)
    #expect(try f.engine.cancel(itemID: item.id) == .cancelled)
    #expect(!f.exists(dir))
}
