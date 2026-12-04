import Foundation
import Testing
@testable import ReclaimCore

private let MB: Int64 = 1_000_000

private func video(_ id: String, bytes: Int64?, seconds: Double, w: Int = 3840, h: Int = 2160,
                   subtypes: AssetSubtypes = [], edited: Bool = false, favorite: Bool = false,
                   source: AssetRecord.Source = .userLibrary) -> AssetRecord {
    AssetRecord(localIdentifier: id, mediaKind: .video, subtypes: subtypes, source: source, isFavorite: favorite,
                hasAdjustments: edited, pixelWidth: w, pixelHeight: h, duration: seconds, resources: [
                    ResourceRecord(kind: .video, uti: "com.apple.quicktime-movie", filename: "\(id).MOV", bytes: bytes ?? 0, isLocal: false),
                ])
}

private func photo(_ id: String, uti: String = "public.heic", bytes: Int64 = 3 * MB, subtypes: AssetSubtypes = [],
                   paired: Int64? = nil, favorite: Bool = false, edited: Bool = false, albums: Int = 0,
                   burst: (String, BurstSelection, Bool)? = nil, year: Int? = nil) -> AssetRecord {
    var res = [ResourceRecord(kind: .photo, uti: uti, filename: "\(id)", bytes: bytes, isLocal: true)]
    if let paired { res.append(ResourceRecord(kind: .pairedVideo, uti: "com.apple.quicktime-movie", filename: "\(id).MOV", bytes: paired, isLocal: false)) }
    var c = DateComponents(); c.year = year; c.month = 6; c.day = 1
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    return AssetRecord(localIdentifier: id, mediaKind: .image, subtypes: subtypes, burstIdentifier: burst?.0,
                       burstSelection: burst?.1 ?? [], representsBurst: burst?.2 ?? false, isFavorite: favorite,
                       hasAdjustments: edited, creationDate: year.map { _ in cal.date(from: c)! },
                       userAlbumCount: albums, resources: res)
}

@Test func bitrateTargets() {
    #expect(BitrateTable.Resolution(width: 3840, height: 2160) == .uhd4K)
    #expect(BitrateTable.Resolution(width: 2160, height: 3840) == .uhd4K)      // portrait
    #expect(BitrateTable.Resolution(width: 1920, height: 1080) == .hd1080)
    #expect(BitrateTable.Resolution(width: 1280, height: 720) == .hd720)
    #expect(BitrateTable.Resolution(width: 640, height: 480) == .sd)
    #expect(BitrateTable.target(.uhd4K) == 18_000_000)                          // fps unknown → 60 fps target
    #expect(BitrateTable.target(.uhd4K, fps: 30) == 12_000_000)
    #expect(ReencodeProfile.Resolution.uhd4K.isSupported && ReencodeProfile.Resolution.hd1080.isSupported)
    #expect(!ReencodeProfile.Resolution.hd720.isSupported && !ReencodeProfile.Resolution.sd.isSupported)
    for preset in ReencodeProfile.Preset.allCases {
        #expect(preset.expectedRatio(.hd720) == nil)
        #expect(preset.expectedRatio(.uhd4K)! < preset.expectedRatio(.hd1080)!)
    }
    #expect(ReencodeProfile.Preset.small.expectedRatio(.uhd4K)! < ReencodeProfile.Preset.high.expectedRatio(.uhd4K)!)
}

@Test func reencodeEstimateAndSkips() {
    let e = SavingsEstimator()
    let lever = e.reencodeVideos([
        video("ok", bytes: 400 * MB, seconds: 60),                          // 4K, 60 s
        video("slomo", bytes: 400 * MB, seconds: 60, subtypes: [.highFrameRate]),
        video("cine", bytes: 400 * MB, seconds: 60, subtypes: [.cinematic]),
        video("edited", bytes: 400 * MB, seconds: 60, edited: true),
        video("small", bytes: 19 * MB, seconds: 10),
        video("prores", bytes: 1_000 * MB, seconds: 10),                    // 800 Mbps
        video("hd", bytes: 100 * MB, seconds: 60, w: 1920, h: 1080),
        video("720p", bytes: 60 * MB, seconds: 60, w: 1280, h: 720),
        video("unknown", bytes: nil, seconds: 60),
    ])
    // Balanced: 4K keeps 41%, 1080p keeps 49%.
    #expect(lever.candidateCount == 2)
    #expect(lever.candidateBytes == 500 * MB)
    #expect(lever.estimatedBytes == (400 * MB - 164_000_000) + (100 * MB - 49_000_000))
    #expect(lever.excluded["slo-mo"]?.count == 1)
    #expect(lever.excluded["Cinematic"]?.count == 1)
    #expect(lever.excluded["edited"]?.count == 1)
    #expect(lever.excluded["under 20 MB"]?.count == 1)
    #expect(lever.excluded["likely ProRes/Log"]?.count == 1)
    #expect(lever.excluded["720p or lower"]?.bytes == 60 * MB)
    #expect(lever.excluded["size unknown"]?.count == 1)
    #expect(lever.kind == .nonDestructive)
}

@Test func livePhotoVideosSkipFavoritesAndEdits() {
    let lever = SavingsEstimator().livePhotoVideos([
        photo("a", subtypes: [.live], paired: 4 * MB),
        photo("b", subtypes: [.live], paired: 2 * MB, albums: 3),   // albums are carried over: still a candidate
        photo("fav", subtypes: [.live], paired: 4 * MB, favorite: true),
        photo("ed", subtypes: [.live], paired: 4 * MB, edited: true),
        photo("unk", subtypes: [.live], paired: 0),
        photo("still", paired: nil),
    ])
    #expect(lever.candidateCount == 2 && lever.estimatedBytes == 6 * MB)
    #expect(lever.excluded["favorite"]?.bytes == 4 * MB)
    #expect(lever.excluded["edited"]?.count == 1)
    #expect(lever.excluded["size unknown"]?.count == 1)
}

@Test func burstFramesOnlyUnpickedAndUnprotected() {
    let lever = SavingsEstimator().burstFrames([
        photo("cover", burst: ("b1", [.autoPick], true)),
        photo("picked", burst: ("b1", [.userPick], false)),
        photo("auto", burst: ("b1", [.autoPick], false)),
        photo("frame1", bytes: 2 * MB, burst: ("b1", [], false)),
        photo("frame2", bytes: 2 * MB, albums: 1, burst: ("b1", [], false)),
    ])
    #expect(lever.candidateCount == 1 && lever.estimatedBytes == 2 * MB)
    #expect(lever.excluded.values.first?.count == 1)
    #expect(lever.kind == .deletionCandidates)
}

@Test func conversionsAndScreenshots() {
    let e = SavingsEstimator()
    let assets = [
        photo("dng", uti: "com.adobe.raw-image", bytes: 20 * MB),
        photo("cr3", uti: "com.canon.cr3-raw-image", bytes: 30 * MB),
        photo("rawEdited", uti: "com.adobe.raw-image", bytes: 20 * MB, edited: true),
        photo("jpg", uti: "public.jpeg", bytes: 10 * MB),
        photo("heic", uti: "public.heic", bytes: 10 * MB),
        photo("shot", uti: "public.png", bytes: 1 * MB, subtypes: [.screenshot]),
        photo("favShot", uti: "public.png", bytes: 1 * MB, subtypes: [.screenshot], favorite: true),
    ]
    let raw = e.rawToHEIC(assets)
    #expect(raw.candidateBytes == 50 * MB && raw.estimatedBytes == Int64(Double(50 * MB) * 0.85))
    #expect(raw.excluded["edited"]?.count == 1)
    let jpeg = e.jpegToHEIC(assets)
    #expect(jpeg.candidateCount == 1 && jpeg.estimatedBytes == Int64(Double(10 * MB) * 0.45))
    let shots = e.screenshots(assets)
    #expect(shots.candidateCount == 1 && shots.estimatedBytes == 1 * MB)
}

private func attachment(_ id: Int64, kind: AttachmentRecord.Kind, bytes: Int64, daysAgo: Double?, now: Date, chat: Int64? = 1) -> AttachmentRecord {
    AttachmentRecord(rowID: id, guid: "\(id)", chatRowID: chat, senderHandle: nil, isFromMe: false,
                     date: daysAgo.map { now.addingTimeInterval(-$0 * 86_400) }, mimeType: nil, uti: nil,
                     transferName: nil, kind: kind, path: nil, isOnDisk: id % 2 == 0, reportedBytes: bytes, fileBytes: nil)
}

@Test func messagesLevers() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let atts = [
        attachment(1, kind: .video, bytes: 50 * MB, daysAgo: 10, now: now),
        attachment(2, kind: .video, bytes: 9 * MB, daysAgo: 400, now: now),
        attachment(3, kind: .image, bytes: 3 * MB, daysAgo: 800, now: now),
        attachment(4, kind: .image, bytes: 1 * MB, daysAgo: nil, now: now),
    ]
    let e = SavingsEstimator()
    let videos = e.messagesVideos(atts)
    #expect(videos.candidateCount == 1 && videos.estimatedBytes == 50 * MB)
    let old = e.messagesOldAttachments(atts, now: now)
    #expect(old.candidateCount == 2 && old.estimatedBytes == 12 * MB)
    #expect(old.excluded["no date"]?.bytes == 1 * MB)
}

@Test func leversAreSortedAndIgnoreSharedAlbums() {
    let assets = [
        video("own", bytes: 400 * MB, seconds: 60),
        video("shared", bytes: 4_000 * MB, seconds: 600, source: .sharedAlbum),
        photo("shot", bytes: 1 * MB, subtypes: [.screenshot]),
    ]
    let levers = SavingsEstimator().levers(assets: assets, attachments: [], now: Date())
    #expect(levers.count == Lever.ID.allCases.count)
    #expect(levers.first?.id == .reencodeVideos)
    #expect(levers.first?.candidateCount == 1)
    #expect(zip(levers, levers.dropFirst()).allSatisfy { $0.estimatedBytes >= $1.estimatedBytes })
}

@Test func photosBreakdown() {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    let assets = [
        video("v", bytes: 100 * MB, seconds: 10),
        video("s", bytes: 50 * MB, seconds: 10, subtypes: [.highFrameRate]),
        photo("live", bytes: 3 * MB, subtypes: [.live], paired: 2 * MB, year: 2020),
        photo("shot", bytes: 1 * MB, subtypes: [.screenshot, .live], year: 2021),   // screenshot wins
        photo("raw", uti: "com.adobe.raw-image", bytes: 20 * MB, year: 2021),
        photo("frame", bytes: 2 * MB, burst: ("b", [], false), year: 2021),
        photo("plain", bytes: 4 * MB, year: 2021),
        video("shared", bytes: 9 * MB, seconds: 5, source: .sharedAlbum),
    ]
    let b = PhotosBreakdown(assets: assets, largestCount: 2, calendar: cal)
    #expect(b.total == Tally(count: 7, bytes: 182 * MB))
    #expect(b.sharedAlbums == Tally(count: 1, bytes: 9 * MB))
    #expect(b.byCategory[.videos]?.bytes == 100 * MB)
    #expect(b.byCategory[.sloMo]?.bytes == 50 * MB)
    #expect(b.byCategory[.livePhotos]?.bytes == 5 * MB)
    #expect(b.byCategory[.screenshots]?.count == 1)
    #expect(b.byCategory[.raw]?.bytes == 20 * MB)
    #expect(b.byCategory[.burstFrames]?.count == 1)
    #expect(b.byCategory[.photos]?.bytes == 4 * MB)
    #expect(b.byYear[2021]?.bytes == 27 * MB && b.byYear[2020]?.bytes == 5 * MB && b.byYear[0]?.count == 2)
    #expect(b.largest.map(\.localIdentifier) == ["v", "s"])
    #expect(b.localBytes == 30 * MB)   // stills are local in the fixture (3+1+20+2+4); videos and Live video parts aren't
}

@Test func messagesBreakdown() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let atts = [
        attachment(1, kind: .video, bytes: 50 * MB, daysAgo: 10, now: now),
        attachment(2, kind: .image, bytes: 5 * MB, daysAgo: 10, now: now, chat: 2),
        attachment(3, kind: .image, bytes: 3 * MB, daysAgo: nil, now: now, chat: nil),
    ]
    var chats = [ConversationRecord(rowID: 1, guid: "a", identifier: "a", displayName: nil, isGroup: false, participants: []),
                 ConversationRecord(rowID: 2, guid: "b", identifier: "b", displayName: nil, isGroup: true, participants: []),
                 ConversationRecord(rowID: 3, guid: "c", identifier: "c", displayName: nil, isGroup: false, participants: [])]
    _ = MessagesScanner.totals(atts, into: &chats)
    let b = MessagesBreakdown(attachments: atts, conversations: chats)
    #expect(b.total.bytes == 58 * MB)
    #expect(b.onThisMac.bytes == 5 * MB)                 // only rowID 2 is "on disk" in this fixture
    #expect(b.byKind[.image]?.count == 2)
    #expect(b.byYear[0]?.bytes == 3 * MB)
    #expect(b.conversations.map(\.rowID) == [1, 2])      // empty chat 3 dropped, largest first
}
