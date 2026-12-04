import Foundation
import Testing
@testable import ReclaimCore

@Suite struct AttachmentExporterTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "reclaim-export-\(UUID().uuidString)")

    func file(_ rel: String, _ text: String) throws -> URL {
        let u = root.appending(path: "src").appending(path: rel)
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
        return u
    }

    func item(_ row: Int64, _ path: URL?, kind: AttachmentRecord.Kind = .image, date: Date?, live: Int64 = 0, inPhotos: Bool = false) -> AttachmentExporter.Item {
        AttachmentExporter.Item(
            attachment: AttachmentRecord(rowID: row, guid: "g\(row)", chatRowID: 1, senderHandle: nil, isFromMe: true, date: date,
                                         mimeType: nil, uti: nil, transferName: nil, kind: kind, path: path?.path,
                                         isOnDisk: path != nil, reportedBytes: 10, fileBytes: 5, livePhotoVideoBytes: live),
            conversation: "Ana / Ben", sender: "Me", inPhotos: inPhotos)
    }

    @Test func copiesWithDatedNamesManifestAndLivePhotoVideo() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let d = try #require(ISO8601DateFormatter().date(from: "2023-05-01T10:00:00Z"))
        let a = try file("aa/1/IMG_1.HEIC", "photo")
        _ = try file("aa/1/IMG_1.MOV", "live video")
        let b = try file("bb/2/IMG_1.HEIC", "other photo")       // same name, same minute
        let out = root.appending(path: "out")
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        let r = try await AttachmentExporter.export([
            item(1, a, date: d, live: 10), item(2, b, date: d), item(3, nil, date: d),
        ], to: out)

        #expect(r.exported == 2)
        #expect(r.notOnMac == 1)
        #expect(r.failures.isEmpty)
        let year = r.folder.appending(path: "Ana - Ben/\(Calendar.current.component(.year, from: d))")
        let names = try FileManager.default.contentsOfDirectory(atPath: year.path).sorted()
        let stamp = AttachmentExporter.stamp(d)
        #expect(names == ["\(stamp) — IMG_1 (2).HEIC", "\(stamp) — IMG_1.HEIC", "\(stamp) — IMG_1.MOV"])
        let attrs = try FileManager.default.attributesOfItem(atPath: year.appending(path: "\(stamp) — IMG_1.HEIC").path)
        #expect((attrs[.modificationDate] as? Date) == d)
        let manifest = try String(contentsOf: r.folder.appending(path: "manifest.csv"), encoding: .utf8)
        #expect(manifest.split(separator: "\n").count == 4)          // header + 3 files
        #expect(manifest.contains(try AttachmentExporter.sha256(a)))
        // Sources untouched.
        #expect(try String(contentsOf: a, encoding: .utf8) == "photo")
    }

    @Test func namesAreMadeSafe() {
        #expect(AttachmentExporter.safe("../a/b:c") == "-a-b-c")
        #expect(AttachmentExporter.safe("  ") == "Untitled")
        #expect(AttachmentExporter.csv("a,\"b\"") == "\"a,\"\"b\"\"\"")
    }
}
