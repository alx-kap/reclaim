import Foundation

/// M2 research spike: how Messages and Photos overlap on this Mac. Splits attachments by
/// direction (sent / received), whether they're on this Mac, and whether they're in Photos;
/// and, for matches, how the Photos item's date relates to the message (taken before sending
/// vs saved after receiving). Aggregates only. Launch: `--spike --duplication-report`.
public enum DuplicationReport {
    public static func run(into r: SpikeReport) async {
        r.section("Messages ↔ Photos duplication report")
        let photos: [AssetRecord], atts: [AttachmentRecord]
        do {
            let indexer = AuditIndexer(store: try IndexStore())
            photos = try indexer.cachedPhotos().assets
            atts = try indexer.cachedMessages().attachments
        } catch { r.add("Index: \(error)"); return }
        let media = atts.filter { $0.kind == .image || $0.kind == .video }
        let matches: [PhotosMatcher.Match]
        do { matches = try await PhotosMatcher(store: try MatchStore()).run(attachments: media, assets: photos) }
        catch { r.add("Matcher: \(error)"); return }
        let byRow = Dictionary(uniqueKeysWithValues: matches.map { ($0.attachmentRowID, $0) })
        let assets = Dictionary(uniqueKeysWithValues: photos.map { ($0.localIdentifier, $0) })
        func gb(_ xs: [AttachmentRecord]) -> String { "\(xs.count) items, \(SpikeReport.gb(xs.reduce(0) { $0 + $1.bytes }))" }

        r.add("Photo/video attachments: \(gb(media))")
        for (label, sent) in [("Sent by me", true), ("Received", false)] {
            let xs = media.filter { $0.isFromMe == sent }
            let local = xs.filter(\.isOnDisk)
            let inPhotos = local.filter { byRow[$0.rowID] != nil }
            r.add("")
            r.add("\(label): \(gb(xs))")
            r.add("  not on this Mac (can't check): \(gb(xs.filter { !$0.isOnDisk }))")
            r.add("  on this Mac and in Photos: \(gb(inPhotos))")
            r.add("  on this Mac, not in Photos: \(gb(local.filter { byRow[$0.rowID] == nil }))")
            for kind in [AttachmentRecord.Kind.image, .video] {
                let k = local.filter { $0.kind == kind }
                r.add("    \(kind): in Photos \(gb(k.filter { byRow[$0.rowID] != nil })) · not \(gb(k.filter { byRow[$0.rowID] == nil }))")
            }
            // When was the Photos item created relative to the message?
            var before = 0, same = 0, after = 0, beforeB: Int64 = 0, sameB: Int64 = 0, afterB: Int64 = 0
            for a in inPhotos {
                guard let m = byRow[a.rowID], let asset = assets[m.assetID], let ad = asset.creationDate, let md = a.date else { continue }
                let dt = ad.timeIntervalSince(md)
                if dt < -3600 { before += 1; beforeB += a.bytes } else if dt > 3600 { after += 1; afterB += a.bytes } else { same += 1; sameB += a.bytes }
            }
            r.add("  Photos item dated: >1 h before the message \(before) (\(SpikeReport.gb(beforeB))) · within 1 h \(same) (\(SpikeReport.gb(sameB))) · >1 h after \(after) (\(SpikeReport.gb(afterB)))")
            let methods = Dictionary(grouping: inPhotos, by: { byRow[$0.rowID]!.method })
            r.add("  by method: " + PhotosMatcher.Method.allCases.map { "\($0): \(methods[$0]?.count ?? 0)" }.joined(separator: ", "))
        }
        // Photos side: how much of the library also lives in Messages.
        let matchedAssets = Set(matches.map(\.assetID))
        let lib = photos.filter { $0.source == .userLibrary }
        let shared = lib.filter { matchedAssets.contains($0.localIdentifier) }
        r.add("")
        r.add("Photos library: \(lib.count) items, \(SpikeReport.gb(lib.reduce(0) { $0 + $1.knownBytes })); also in Messages: \(shared.count) items, \(SpikeReport.gb(shared.reduce(0) { $0 + $1.knownBytes }))")
        let multi = Dictionary(grouping: matches, by: \.assetID).filter { $0.value.count > 1 }
        r.add("Photos items matched by more than one attachment (sent to several chats): \(multi.count), extra copies \(multi.values.reduce(0) { $0 + $1.count - 1 })")
        let sources = Dictionary(grouping: photos.filter { matchedAssets.contains($0.localIdentifier) }, by: \.source)
        r.add("Matched Photos items by source: " + sources.map { "\($0.key.rawValue): \($0.value.count)" }.joined(separator: ", "))
    }
}
