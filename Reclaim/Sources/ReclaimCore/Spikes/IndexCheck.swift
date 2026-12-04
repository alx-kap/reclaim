import Foundation

/// Exercises IndexStore + AuditIndexer on the real data: full, cached, incremental.
public enum IndexCheck {
    public static func run(into r: SpikeReport) async {
        r.section("IndexStore check")
        let clock = ContinuousClock()
        do {
            let store = try IndexStore()
            let indexer = AuditIndexer(store: store)
            var t = clock.now
            let first = try await indexer.refreshPhotos()
            r.add("Photos refresh 1: \(first) in \(SpikeReport.secs(clock.now - t))")
            t = clock.now
            let msgs = try await indexer.refreshMessages()
            r.add("Messages refresh: \(msgs.attachments.count) attachments in \(SpikeReport.secs(clock.now - t))")
            t = clock.now
            let cp = try indexer.cachedPhotos()
            let cpTime = clock.now - t
            t = clock.now
            let cm = try indexer.cachedMessages()
            r.add("Cache load: \(cp.assets.count) assets in \(SpikeReport.secs(cpTime)); \(cm.attachments.count) attachments + \(cm.conversations.count) chats in \(SpikeReport.secs(clock.now - t))")
            r.add("Cached bytes: photos \(SpikeReport.gb(cp.assets.reduce(0) { $0 + $1.knownBytes })), messages \(SpikeReport.gb(cm.attachments.reduce(0) { $0 + $1.bytes }))")
            t = clock.now
            let second = try await indexer.refreshPhotos()
            r.add("Photos refresh 2: \(second) in \(SpikeReport.secs(clock.now - t))")
            let after = try indexer.cachedPhotos()
            r.add("After refresh 2: \(after.assets.count) assets, \(SpikeReport.gb(after.assets.reduce(0) { $0 + $1.knownBytes }))")
            let size = (try? FileManager.default.attributesOfItem(atPath: IndexStore.defaultURL.path)[.size] as? Int64) ?? 0
            r.add("index.sqlite: \(SpikeReport.gb(size))")
        } catch {
            r.add("Failed: \(error)")
        }
    }
}
