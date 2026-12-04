import Foundation
import Testing
@testable import ReclaimCore

@Test func csvEscaping() {
    #expect(AuditExport.csvField("plain") == "plain")
    #expect(AuditExport.csvField("a,b") == "\"a,b\"")
    #expect(AuditExport.csvField("say \"hi\"") == "\"say \"\"hi\"\"\"")
    #expect(AuditExport.csvField("two\nlines") == "\"two\nlines\"")
}

private func sample() -> (AuditExport.Input, [ConversationRecord]) {
    let asset = AssetRecord(localIdentifier: "ID-1/L0/001", mediaKind: .video, creationDate: Date(timeIntervalSince1970: 1_700_000_000),
                            pixelWidth: 3840, pixelHeight: 2160, duration: 61.5, resources: [
                                ResourceRecord(kind: .video, uti: "com.apple.quicktime-movie", filename: "IMG_SECRET.MOV",
                                               bytes: 400_000_000, isLocal: false)])
    let att = AttachmentRecord(rowID: 1, guid: "g", chatRowID: 1, senderHandle: "+15551234567", isFromMe: false,
                               date: Date(timeIntervalSince1970: 1_700_000_000), mimeType: "video/quicktime", uti: nil,
                               transferName: "private.mov", kind: .video, path: "/x/private.mov", isOnDisk: true,
                               reportedBytes: 50_000_000, fileBytes: 50_000_000)
    var chats = [ConversationRecord(rowID: 1, guid: "c", identifier: "+15551234567", displayName: "Family, \"the\" best",
                                    isGroup: true, participants: ["+15551234567", "ann@example.com"])]
    _ = MessagesScanner.totals([att], into: &chats)
    let levers = SavingsEstimator().levers(assets: [asset], attachments: [att], now: Date(timeIntervalSince1970: 1_800_000_000))
    let input = AuditExport.Input(assets: [asset], photos: PhotosBreakdown(assets: [asset]),
                                  messages: MessagesBreakdown(attachments: [att], conversations: chats),
                                  levers: levers, appleFiguresGB: [("Photos", 400), ("Messages", 217)],
                                  date: Date(timeIntervalSince1970: 1_800_000_000))
    return (input, chats)
}

@Test func markdownIsShareable() {
    let (input, _) = sample()
    let md = AuditExport.markdown(input)
    #expect(md.contains("| Photos | 400 GB | 400 MB |"))
    #expect(md.contains("| Messages | 217 GB | 50 MB |"))
    #expect(md.contains("Re-encode large videos"))
    // No names, handles or file names.
    for secret in ["Family", "+1555", "ann@example.com", "IMG_SECRET", "private.mov", "ID-1/L0/001"] {
        #expect(!md.contains(secret), "markdown leaks \(secret)")
    }
}

@Test func writesFolderWithAllFiles() throws {
    let (input, _) = sample()
    let parent = FileManager.default.temporaryDirectory.appending(path: "reclaim-export-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: parent) }
    try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
    let folder = try AuditExport.write(input, to: parent) { $0.displayName ?? $0.identifier }
    let second = try AuditExport.write(input, to: parent) { $0.displayName ?? $0.identifier }
    #expect(folder.lastPathComponent.hasPrefix("Reclaim audit "))
    #expect(second.lastPathComponent.hasSuffix("(2)"))
    let files = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    #expect(files == ["conversations.csv", "levers.csv", "photos.csv", "summary.md"])
    let photos = try String(contentsOf: folder.appending(path: "photos.csv"), encoding: .utf8)
    #expect(photos.hasPrefix("local_identifier,source,category"))
    #expect(photos.contains("ID-1/L0/001,userLibrary,Videos,"))
    #expect(!photos.contains("IMG_SECRET"))           // no file names in CSV either
    let convs = try String(contentsOf: folder.appending(path: "conversations.csv"), encoding: .utf8)
    #expect(convs.contains("\"Family, \"\"the\"\" best\",1,2,1,50000000,50000000,0,50000000,0,"))
}
