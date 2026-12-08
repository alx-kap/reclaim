import CoreGraphics
import Foundation
import ImageIO

/// Sample data for README and website screenshots: `Reclaim --demo` shows a made-up library
/// and made-up Messages conversations with stock photos, so no one's real photos, names or
/// messages end up in a screenshot. In demo mode Reclaim reads nothing from Photos or Messages
/// and writes only under ~/Library/Caches/Reclaim Demo (see `ReclaimPaths`).
///
/// Thumbnails come from JPEGs in ~/Library/Caches/Reclaim Demo/images (any stock photos;
/// none are in the repo). Everything is generated from a fixed seed, so screenshots repeat.
public enum DemoLibrary {
    public static var isActive: Bool { ProcessInfo.processInfo.arguments.contains("--demo") }

    static var imagesDir: URL { ReclaimPaths.demo.appending(path: "images") }

    /// Base names of the stock photos, e.g. "p10" for images/p10.jpg.
    static let imageNames: [String] = {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: imagesDir.path)) ?? []
        let names = files.filter { $0.hasSuffix(".jpg") }.map { String($0.dropLast(4)) }.sorted()
        return names.isEmpty ? ["missing"] : names
    }()

    /// Free iCloud space shown on Home.
    public static let icloudFreeBytes: Int64 = 7_400_000_000
    /// "Now" for the sample data, so dates don't drift between screenshot runs.
    static let now = Date(timeIntervalSince1970: 1_796_083_200)   // 2026-12-01

    // MARK: Ids and thumbnails

    /// Asset ids look like "demo/p10/2": stock photo p10, variant 2 (a slightly different crop,
    /// so similar-photo groups look like bursts).
    static func id(_ image: String, _ variant: Int) -> String { "demo/\(image)/\(variant)" }

    public static func isDemoID(_ id: String) -> Bool { id.hasPrefix("demo/") }

    /// A thumbnail for a demo id, about `pixels` on its long edge.
    public static func thumbnail(_ id: String, pixels: CGFloat) -> CGImage? {
        let parts = id.split(separator: "/")
        guard parts.count == 3, let variant = Int(parts[2]) else { return nil }
        let url = imagesDir.appending(path: "\(parts[1]).jpg")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(pixels, 64) * 1.15,
              ] as CFDictionary) else { return nil }
        guard variant > 0 else { return image }
        // Each variant is a slightly shifted, tighter crop of the same photo.
        let w = CGFloat(image.width), h = CGFloat(image.height)
        let scale = 1 - 0.04 * CGFloat(min(variant, 4))
        let dx = (w - w * scale) * (variant.isMultiple(of: 2) ? 0.25 : 0.75)
        let dy = (h - h * scale) * 0.5
        return image.cropping(to: CGRect(x: dx, y: dy, width: w * scale, height: h * scale)) ?? image
    }

    /// File path of a stock photo, used as a demo attachment's file so Quick Look can draw it.
    static func path(_ image: String) -> String { imagesDir.appending(path: "\(image).jpg").path }

    // MARK: Random numbers (fixed seed)

    struct RNG {
        var state: UInt64
        mutating func next() -> UInt64 {   // SplitMix64
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
        mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }
        mutating func chance(_ p: Double) -> Bool { unit() < p }
        mutating func date(fromYear year: Int) -> Date {
            let start = DateComponents(calendar: .init(identifier: .gregorian), year: year, month: 1, day: 1).date!
            // Recent years hold more items, like real libraries.
            return start.addingTimeInterval(now.timeIntervalSince(start) * pow(unit(), 0.6))
        }
    }

    // MARK: Photos

    public static func photos() -> AuditIndexer.PhotosData {
        var rng = RNG(state: 1)
        var assets: [AssetRecord] = []
        let names = imageNames
        func image(_ i: Int) -> String { names[i % names.count] }
        for i in 0..<9_400 {
            let live = rng.chance(0.4)
            var resources = [ResourceRecord(kind: .photo, uti: "public.heic", filename: "IMG_\(1000 + i).HEIC",
                                            bytes: Int64(1_800_000 + rng.int(0...3_700_000)), isLocal: false)]
            if live {
                resources.append(ResourceRecord(kind: .pairedVideo, uti: "com.apple.quicktime-movie", filename: "IMG_\(1000 + i).MOV",
                                                bytes: Int64(2_000_000 + rng.int(0...2_400_000)), isLocal: false))
            }
            assets.append(AssetRecord(localIdentifier: id(image(i), 0), mediaKind: .image, subtypes: live ? .live : [],
                                      isFavorite: rng.chance(0.05), creationDate: rng.date(fromYear: 2014),
                                      pixelWidth: 4032, pixelHeight: 3024,
                                      userAlbumCount: rng.chance(0.15) ? rng.int(1...2) : 0, resources: resources))
        }
        for i in 0..<600 {
            assets.append(AssetRecord(localIdentifier: id(image(i + 7), 0), mediaKind: .image, subtypes: .screenshot,
                                      creationDate: rng.date(fromYear: 2018), pixelWidth: 1179, pixelHeight: 2556,
                                      resources: [ResourceRecord(kind: .photo, uti: "public.png", filename: "IMG_\(5000 + i).PNG",
                                                                 bytes: Int64(400_000 + rng.int(0...2_600_000)), isLocal: false)]))
        }
        assets += videoAssets()
        return AuditIndexer.PhotosData(assets: assets, scannedAt: now)
    }

    /// Videos: mostly 1080p and 4K, a few 720p; sizes follow iPhone bitrates.
    static func videoAssets() -> [AssetRecord] {
        var rng = RNG(state: 2)
        let names = imageNames
        var out: [AssetRecord] = []
        for i in 0..<700 {
            let r = rng.unit()
            let (w, h, mbPerMinute): (Int, Int, Double) = r < 0.3 ? (3840, 2160, 170) : r < 0.85 ? (1920, 1080, 60) : (1280, 720, 40)
            let duration = 5 + 300 * pow(rng.unit(), 2.2)
            let bytes = Int64(duration / 60 * mbPerMinute * 600_000 * (0.85 + 0.3 * rng.unit()))
            out.append(AssetRecord(localIdentifier: id(names[(i * 7 + 3) % names.count], i / names.count), mediaKind: .video,
                                   isFavorite: rng.chance(0.06), creationDate: rng.date(fromYear: 2015),
                                   pixelWidth: w, pixelHeight: h, duration: duration,
                                   userAlbumCount: rng.chance(0.12) ? 1 : 0,
                                   resources: [ResourceRecord(kind: .video, uti: "com.apple.quicktime-movie",
                                                              filename: "IMG_\(7000 + i).MOV", bytes: bytes, isLocal: false)]))
        }
        return out
    }

    // MARK: Make Videos Smaller

    public static func videoCandidates() -> [VideoCandidate] {
        var rng = RNG(state: 3)
        return videoAssets().compactMap { a -> VideoCandidate? in
            guard a.pixelHeight > 720 else { return nil }
            return VideoCandidate(id: a.localIdentifier, creationDate: a.creationDate, duration: a.duration,
                                  pixelWidth: a.pixelWidth, pixelHeight: a.pixelHeight, bytes: a.knownBytes,
                                  isFavorite: a.isFavorite, albumCount: a.userAlbumCount, hasLocation: rng.chance(0.7),
                                  filename: a.resources.first?.filename ?? "IMG.MOV", excludedBecause: nil)
        }
    }

    // MARK: Similar Photos

    public static func similarGroups() -> (assets: [AssetRecord], groups: [ScoredGroup]) {
        var rng = RNG(state: 4)
        var assets: [AssetRecord] = []
        var groups: [ScoredGroup] = []
        let reasonSets: [[ShotPick.Reason]] = [[.sharpest, .eyesOpen], [.bestFaces], [.bestLooking, .sharpest],
                                               [.bestExposure], [.bestOverall], [.eyesOpen, .bestFaces]]
        for (g, image) in imageNames.enumerated() {
            let size = rng.int(2...5)
            let date = rng.date(fromYear: 2017)
            var picks: [ShotPick] = []
            for v in 0..<size {
                let assetID = id(image, v)
                assets.append(AssetRecord(localIdentifier: assetID, mediaKind: .image, creationDate: date.addingTimeInterval(Double(v)),
                                          pixelWidth: 4032, pixelHeight: 3024,
                                          resources: [ResourceRecord(kind: .photo, uti: "public.heic", filename: "IMG_\(9000 + g * 10 + v).HEIC",
                                                                     bytes: Int64(2_200_000 + rng.int(0...3_000_000)), isLocal: false)]))
                picks.append(ShotPick(assetID: assetID, score: 1 - Double(v) * 0.11 - rng.unit() * 0.05,
                                      reasons: v == 0 ? reasonSets[g % reasonSets.count] : [], isKeeper: v == 0, isProtected: false))
            }
            groups.append(ScoredGroup(group: SimilarGroup(kind: .photos, assetIDs: picks.map(\.assetID)), picks: picks))
        }
        return (assets, groups)
    }

    // MARK: Messages

    struct Person { let name: String; let handle: String }

    public static func messages() -> AuditIndexer.MessagesData {
        var rng = RNG(state: 5)
        let people = ["Mom", "Dad", "Jordan Lee", "Sam Rivera", "Priya Patel", "Chris Taylor", "Emma", "Maya Chen",
                      "Leo", "Nina Alvarez", "Ben Carter", "Olivia Brooks"].enumerated().map {
            Person(name: $0.element, handle: "+1 (555) 01\(String(format: "%02d", $0.offset + 10))")
        }
        let chats: [(name: String, members: [Int], group: Bool, weight: Double)] = [
            ("Family", [0, 1, 6, 8], true, 3.0), ("Mom", [0], false, 2.4), ("Weekend Crew", [2, 3, 5, 9], true, 1.8),
            ("Jordan Lee", [2], false, 1.3), ("Priya Patel", [4], false, 1.0), ("Book Club", [4, 7, 11], true, 0.7),
            ("Dad", [1], false, 0.9), ("Sam Rivera", [3], false, 0.6), ("Soccer Parents", [5, 10, 11], true, 0.8),
            ("Maya Chen", [7], false, 0.5), ("Emma", [6], false, 0.6), ("Chris Taylor", [5], false, 0.3),
        ]
        let totalWeight = chats.reduce(0) { $0 + $1.weight }
        let names = imageNames
        var attachments: [AttachmentRecord] = []
        var conversations: [ConversationRecord] = []
        var row: Int64 = 1
        for (c, chat) in chats.enumerated() {
            let chatRow = Int64(c + 1)
            var totals = ConversationRecord.Totals()
            for _ in 0..<Int(6_500 * chat.weight / totalWeight) {
                let r = rng.unit()
                let kind: AttachmentRecord.Kind = r < 0.74 ? .image : r < 0.95 ? .video : .other
                let bytes: Int64 = switch kind {
                case .image: Int64(900_000 + rng.int(0...3_100_000))
                case .video: Int64(4_000_000 + 100_000_000 * pow(rng.unit(), 2.4))
                default: Int64(150_000 + rng.int(0...2_800_000))
                }
                let fromMe = rng.chance(0.35)
                let sender = chat.members[rng.int(0...(chat.members.count - 1))]
                let image = names[Int(row) % names.count]
                let ext = kind == .video ? "MOV" : kind == .image ? "HEIC" : "pdf"
                let a = AttachmentRecord(rowID: row, guid: "demo-\(row)", chatRowID: chatRow,
                                         senderHandle: fromMe ? nil : people[sender].handle, isFromMe: fromMe,
                                         date: rng.date(fromYear: 2016),
                                         mimeType: kind == .video ? "video/quicktime" : kind == .image ? "image/heic" : "application/pdf",
                                         uti: nil, transferName: "IMG_\(2000 + row).\(ext)", kind: kind,
                                         path: kind == .other ? nil : path(image), isOnDisk: true,
                                         reportedBytes: bytes, fileBytes: bytes)
                attachments.append(a)
                totals.add(a)
                row += 1
            }
            conversations.append(ConversationRecord(rowID: chatRow, guid: "demo-chat-\(c)", identifier: people[chat.members[0]].handle,
                                                    displayName: chat.name, isGroup: chat.group,
                                                    participants: chat.members.map { people[$0].handle }, totals: totals))
        }
        return AuditIndexer.MessagesData(attachments: attachments, conversations: conversations,
                                         unassigned: ConversationRecord.Totals(), scannedAt: now)
    }

    /// Display names for the made-up phone numbers.
    public static func name(forHandle handle: String) -> String? {
        let names = ["Mom", "Dad", "Jordan Lee", "Sam Rivera", "Priya Patel", "Chris Taylor", "Emma", "Maya Chen",
                     "Leo", "Nina Alvarez", "Ben Carter", "Olivia Brooks"]
        guard handle.hasPrefix("+1 (555) 01"), let n = Int(handle.suffix(2)), (10..<10 + names.count).contains(n) else { return nil }
        return names[n - 10]
    }

    /// About 45% of photos and videos sent in Messages are also in the library.
    public static func matches(attachments: [AttachmentRecord]) -> [Int64: PhotosMatcher.Match] {
        var rng = RNG(state: 6)
        var out: [Int64: PhotosMatcher.Match] = [:]
        for a in attachments where (a.kind == .image || a.kind == .video) && rng.chance(0.45) {
            out[a.rowID] = PhotosMatcher.Match(attachmentRowID: a.rowID, assetID: id(imageNames[Int(a.rowID) % imageNames.count], 0),
                                               method: .identicalFile, correlation: 0.99, fineCorrelation: nil)
        }
        return out
    }
}
