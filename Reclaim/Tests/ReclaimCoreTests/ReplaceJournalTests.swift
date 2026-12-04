import Foundation
import Testing
@testable import ReclaimCore

private func tempJournal() throws -> (ReplaceJournal, URL) {
    let url = FileManager.default.temporaryDirectory.appending(path: "reclaim-journal-\(UUID().uuidString).sqlite")
    return (try ReplaceJournal(url: url), url)
}

private let snap = ReplaceJournal.Snapshot(
    creationDate: Date(timeIntervalSince1970: 1_700_000_000.123), latitude: 48.8584, longitude: 2.2945, altitude: 35,
    isFavorite: true, albumIDs: ["b", "a"], duration: 12.0, pixelWidth: 2160, pixelHeight: 3840,
    originalFilename: "IMG_1.MOV", originalBytes: 100_000_000)

@Test func journalRecordsStatesAndHistory() throws {
    let (j, url) = try tempJournal()
    defer { try? FileManager.default.removeItem(at: url) }
    let item = try j.add(batch: "b1", sourceID: "src/L0/001", preset: "balanced", snapshot: snap)
    #expect(item.snapshot?.albumIDs == ["a", "b"])
    try j.add(batch: "b1", sourceID: "src2", preset: "balanced", state: .skipped, snapshot: nil, note: "slo-mo")
    try j.update(item.id, to: .downloaded)
    try j.update(item.id, to: .transformed, outputBytes: 40_000_000)
    try j.update(item.id, to: .creating)
    try j.update(item.id, to: .created, newID: "new/L0/001")

    let items = try j.items(batch: "b1")
    #expect(items.count == 2)
    #expect(items[0].state == .created && items[0].outputBytes == 40_000_000 && items[0].newID == "new/L0/001")
    #expect(items[0].snapshot == snap)                           // dates survive to the millisecond
    #expect(items[1].state == .skipped && items[1].note == "slo-mo")
    #expect(try j.unfinished().map(\.id) == [item.id])
    #expect(try j.events(item.id).map(\.0) == [.planned, .downloaded, .transformed, .creating, .created])
}

@Test func journalSurvivesReopen() throws {
    let (j, url) = try tempJournal()
    defer { try? FileManager.default.removeItem(at: url) }
    let item = try j.add(batch: "b", sourceID: "s", preset: "small", snapshot: snap)
    try j.update(item.id, to: .deleteRequested)
    let again = try ReplaceJournal(url: url)
    #expect(try again.items().first?.state == .deleteRequested)
}
