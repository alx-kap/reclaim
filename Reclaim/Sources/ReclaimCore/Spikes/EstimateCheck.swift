import Foundation

/// Runs SavingsEstimator and the breakdowns on the cached index (no scan).
public enum EstimateCheck {
    public static func run(into r: SpikeReport) {
        r.section("SavingsEstimator check")
        do {
            let indexer = AuditIndexer(store: try IndexStore())
            let photos = try indexer.cachedPhotos()
            let messages = try indexer.cachedMessages()
            r.add("Cache: \(photos.assets.count) assets, \(messages.attachments.count) attachments")
            for l in SavingsEstimator().levers(assets: photos.assets, attachments: messages.attachments) {
                r.add("\(l.title) [\(l.milestone), \(l.kind.rawValue)]: ~\(SpikeReport.gb(l.estimatedBytes)) from \(l.candidateCount) items (\(SpikeReport.gb(l.candidateBytes)))")
                for (k, v) in l.excluded.sorted(by: { $0.value.bytes > $1.value.bytes }) {
                    r.add("    excluded \(k): \(v.count) items, \(SpikeReport.gb(v.bytes))")
                }
            }
            let pb = PhotosBreakdown(assets: photos.assets)
            r.add("")
            r.add("Photos: \(pb.total.text); shared albums \(pb.sharedAlbums.text); unknown-size resources \(pb.unknownSizeResources)")
            for (c, t) in pb.byCategory.sorted(by: { $0.value.bytes > $1.value.bytes }) { r.add("  \(c.rawValue): \(t.text)") }
            r.add("  by year: " + pb.byYear.sorted { $0.key < $1.key }.map { "\($0.key): \(SpikeReport.gb($0.value.bytes))" }.joined(separator: ", "))
            r.add("  largest: " + pb.largest.prefix(5).map { SpikeReport.gb($0.knownBytes) }.joined(separator: ", "))
            let mb = MessagesBreakdown(attachments: messages.attachments, conversations: messages.conversations)
            r.add("Messages: \(mb.total.text); on this Mac \(mb.onThisMac.text); conversations with attachments \(mb.conversations.count)")
        } catch {
            r.add("Failed: \(error)")
        }
    }
}
