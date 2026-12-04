import Foundation

/// Runs the real `MessagesScanner` and reports aggregates (no names) to compare with S2.
public enum MessagesScannerCheck {
    public static func run(into r: SpikeReport) async {
        r.section("MessagesScanner check")
        var result: MessagesScanner.Result?
        do {
            for try await e in MessagesScanner().scan() {
                if case .finished(let res) = e { result = res }
            }
        } catch {
            r.add("Scan failed: \(error)")
            return
        }
        guard let res = result else { r.add("Stream ended without .finished (cancelled)"); return }
        let atts = res.attachments
        func sum(_ f: (AttachmentRecord) -> Int64) -> Int64 { atts.reduce(0) { $0 + f($1) } }
        r.add("Time: \(SpikeReport.secs(res.duration)); messages \(res.messageCount); attachments \(atts.count); conversations \(res.conversations.count); max ROWID \(res.maxAttachmentRowID)")
        r.add("reported total_bytes: \(SpikeReport.gb(sum(\.reportedBytes)))")
        r.add("bytes (total_bytes, measured when 0): \(SpikeReport.gb(sum(\.bytes)))")
        r.add("  of which Live Photo videos: \(SpikeReport.gb(sum(\.livePhotoVideoBytes))) (\(atts.filter { $0.livePhotoVideoBytes > 0 }.count) images); extra local files not counted: \(SpikeReport.gb(sum(\.extraLocalBytes)))")
        r.add("  on this Mac: \(SpikeReport.gb(atts.filter(\.isOnDisk).reduce(0) { $0 + $1.bytes })); not on this Mac: \(SpikeReport.gb(atts.filter { !$0.isOnDisk }.reduce(0) { $0 + $1.bytes })) (\(atts.filter { !$0.isOnDisk }.count) items)")
        r.add("Unassigned (no chat): \(res.unassigned.count) items, \(SpikeReport.gb(res.unassigned.bytes))")
        r.add("By kind:")
        for k in AttachmentRecord.Kind.allCases {
            let xs = atts.filter { $0.kind == k }
            r.add("  \(k.rawValue): \(xs.count) items, \(SpikeReport.gb(xs.reduce(0) { $0 + $1.bytes }))")
        }
        let measured = atts.filter { $0.fileBytes != nil }
        r.add("On disk: total_bytes \(SpikeReport.gb(measured.reduce(0) { $0 + $1.reportedBytes })) vs file + Live Photo video \(SpikeReport.gb(measured.reduce(0) { $0 + $1.fileBytes! + $1.livePhotoVideoBytes })); rows with total_bytes 0 \(atts.filter { $0.reportedBytes == 0 }.count)")
        r.add("Per kind: reported | on-disk file | Live Photo video | extra local")
        for k in AttachmentRecord.Kind.allCases {
            let xs = atts.filter { $0.kind == k }
            r.add("  \(k.rawValue): \(SpikeReport.gb(xs.reduce(0) { $0 + $1.reportedBytes })) | \(SpikeReport.gb(xs.reduce(0) { $0 + ($1.fileBytes ?? 0) })) | \(SpikeReport.gb(xs.reduce(0) { $0 + $1.livePhotoVideoBytes })) | \(SpikeReport.gb(xs.reduce(0) { $0 + $1.extraLocalBytes }))")
        }
        let convSum = res.conversations.reduce(Int64(0)) { $0 + $1.totals.bytes } + res.unassigned.bytes
        r.add("Conversation totals + unassigned = \(SpikeReport.gb(convSum)) (must equal bytes above)")
        r.add("Conversations with attachments: \(res.conversations.filter { $0.totals.count > 0 }.count)")
        r.add("Top 10 (no names):")
        for c in res.conversations.sorted(by: { $0.totals.bytes > $1.totals.bytes }).prefix(10) {
            let t = c.totals
            let video = t.bytesByKind[.video] ?? 0
            r.add("  \(c.isGroup ? "group" : "1:1") \(c.participants.count)p: \(t.count) items, \(SpikeReport.gb(t.bytes)), video \(SpikeReport.gb(video)), on Mac \(t.bytes > 0 ? Int(100 * t.bytesOnDisk / t.bytes) : 0)%")
        }
    }
}
