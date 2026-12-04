import Foundation
import Testing
@testable import ReclaimCore

private func tempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appending(path: "reclaim-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

@Test func snapshotIncludesUncheckpointedWALRows() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let live = dir.appending(path: "chat.db")
    // Keep the writer open so the rows stay in the WAL, as with a running Messages app.
    let writer = try SQLiteDatabase(path: live.path, readOnly: false)
    try writer.execute("PRAGMA journal_mode=WAL; PRAGMA wal_autocheckpoint=0;")
    try writer.execute("CREATE TABLE attachment (ROWID INTEGER PRIMARY KEY, total_bytes INTEGER);")
    try writer.execute("INSERT INTO attachment (total_bytes) VALUES (100), (250);")
    #expect(FileManager.default.fileExists(atPath: live.path + "-wal"))

    let snap = try ChatDBSnapshot.make(from: live, in: dir.appending(path: "work"))
    defer { snap.remove() }
    let db = try snap.open()
    var sum: Int64 = 0
    try db.query("SELECT SUM(total_bytes) FROM attachment") { sum = $0.int(0) }
    #expect(sum == 350)
    #expect(throws: SQLiteDatabase.Error.self) { try db.execute("DELETE FROM attachment") }
    _ = writer
}

@Test func fullDiskAccessReportsMissingDatabase() throws {
    #expect(FullDiskAccess.check(path: "/nonexistent/chat.db") == .noMessagesDatabase)
}

@Test func fullDiskAccessReportsDeniedOnUnreadableFile() throws {
    let dir = try tempDir()
    defer { try? FileManager.default.removeItem(at: dir) }
    let f = dir.appending(path: "chat.db")
    try Data("x".utf8).write(to: f)
    try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: f.path)
    #expect(FullDiskAccess.check(path: f.path) == .denied)
    #expect(FullDiskAccess.check(path: dir.path) == .granted) // directories open O_RDONLY fine
}
