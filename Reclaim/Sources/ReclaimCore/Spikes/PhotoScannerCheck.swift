import Foundation

/// Runs the real `PhotoScanner` on the library and reports aggregates to compare with S1.
public enum PhotoScannerCheck {
    public static func run(into r: SpikeReport) async {
        r.section("PhotoScanner check")
        r.add("Caller task cancelled at start: \(Task.isCancelled)")
        // Cancellation: stop after the first batch and time how quickly the stream ends.
        let clock = ContinuousClock()
        let tc = clock.now
        let cancelTask = Task {
            var batches = 0
            for try await event in PhotoScanner().scan() {
                if case .batch = event { batches += 1; if batches == 1 { break } }
            }
            return batches
        }
        let cancelled = (try? await cancelTask.value) ?? -1
        r.add("Cancel after first batch: stopped after \(cancelled) batch(es), \(SpikeReport.secs(clock.now - tc))")

        r.add("Caller task cancelled before full scan: \(Task.isCancelled)")
        var records: [AssetRecord] = []
        do {
            for try await event in PhotoScanner().scan() {
                switch event {
                case .batch(let b): records += b
                case .finished(let s):
                    r.add("Assets: \(s.assetCount); user albums: \(s.userAlbumCount)")
                    r.add("Album map: \(SpikeReport.secs(s.albumMapTime)); enumeration: \(SpikeReport.secs(s.enumerationTime))")
                default: break
                }
            }
        } catch {
            r.add("Scan failed: \(error)")
            return
        }
        let known = records.reduce(Int64(0)) { $0 + $1.knownBytes }
        r.add("Records: \(records.count); known bytes \(SpikeReport.gb(known)); resources with unknown size \(records.reduce(0) { $0 + $1.unknownSizeCount })")
        var bySource: [AssetRecord.Source: Tally] = [:]
        for a in records { bySource[a.source, default: Tally()].add(a.knownBytes) }
        r.add("By source: " + bySource.map { "\($0.key.rawValue) \($0.value.text)" }.sorted().joined(separator: "; "))
        let inAlbums = records.filter { $0.userAlbumCount > 0 }
        r.add("In at least one user album: \(inAlbums.count); in 2+: \(records.filter { $0.userAlbumCount > 1 }.count)")
        r.add("Protected from auto-selection: \(records.filter(\.isProtectedFromAutoSelection).count)")
        let unknownKinds = Set(records.flatMap { $0.resources.map(\.kind) }.filter { if case .other = $0 { true } else { false } })
        r.add("Unmapped resource kinds: \(unknownKinds.map(\.rawValue).sorted())")
    }
}
