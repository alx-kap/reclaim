import AVFoundation
import Foundation

/// M3 spike: what an encode keeps. Encodes the cached comparison originals at Balanced into
/// ~/Library/Caches/Reclaim/work/carryover/ (kept for inspection) and compares tracks, track
/// associations, Dolby Vision and container metadata with the original. Read-only for Photos.
public enum CarryOverCheck {
    public static func run(into r: SpikeReport, status: @escaping @Sendable (String) -> Void) async {
        r.section("M3 carry-over check — Balanced encode of the cached originals")
        let originals = ReclaimPaths.work.appending(path: "compare-originals")
        let outDir = ReclaimPaths.work.appending(path: "carryover")
        try? FileManager.default.removeItem(at: outDir)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        let dirs = (try? FileManager.default.contentsOfDirectory(at: originals, includingPropertiesForKeys: nil)) ?? []
        let files = dirs.compactMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil).first }
        guard !files.isEmpty else { r.add("No cached originals; run --compare-encoders first."); return }
        for (n, src) in files.enumerated() {
            if Task.isCancelled { return }
            status("Video \(n + 1)/\(files.count)")
            let out = outDir.appending(path: "\(n + 1)-\(src.deletingPathExtension().lastPathComponent).mov")
            do {
                let res = try await VideoReencoder.encode(src, to: out, settings: .init(preset: .balanced))
                let a = try await describe(src), b = try await describe(out)
                r.add("\(n + 1) \(src.lastPathComponent): ratio \(String(format: "%.2f", res.ratio)), dropped tracks \(res.droppedTracks), Dolby Vision \(a.dv ? (res.droppedDolbyVision ? "DROPPED" : "kept") : "n/a")")
                r.add("   tracks  in: \(a.tracks)")
                r.add("   tracks out: \(b.tracks)")
                let missing = a.keys.subtracting(b.keys), extra = b.keys.subtracting(a.keys)
                r.add("   container metadata: \(a.keys.count) in, \(b.keys.count) out" + (missing.isEmpty ? "" : ", missing \(missing.sorted())") + (extra.isEmpty ? "" : ", extra \(extra.sorted())"))
                if a.values != b.values { r.add("   container values differ: \(a.values.filter { b.values[$0.key] != $0.value }.keys.sorted())") }
            } catch {
                r.add("\(n + 1) \(src.lastPathComponent): failed: \(error)")
            }
        }
        r.add("Outputs kept in \(outDir.path)")
    }

    struct Description { var tracks: [String]; var keys: Set<String>; var values: [String: String]; var dv: Bool }

    static func describe(_ url: URL) async throws -> Description {
        let asset = AVURLAsset(url: url)
        var tracks: [String] = []
        for t in try await asset.load(.tracks) {
            var s = t.mediaType.rawValue
            if t.mediaType == .metadata, let fd = try await t.load(.formatDescriptions).first {
                let ids = (CMMetadataFormatDescriptionGetIdentifiers(fd) as? [String] ?? []).map { $0.components(separatedBy: ".").last ?? $0 }
                s += "(" + Set(ids).sorted().joined(separator: ",")
                var n = 0
                let reader = try AVAssetReader(asset: asset)
                let o = AVAssetReaderTrackOutput(track: t, outputSettings: nil)
                reader.add(o); reader.startReading()
                while o.copyNextSampleBuffer() != nil { n += 1 }
                s += " ×\(n)"
                for type in try await t.load(.availableTrackAssociationTypes) { s += " \(type.rawValue)" }
                s += ")"
            }
            tracks.append(s)
        }
        var values: [String: String] = [:]
        for item in try await asset.load(.metadata) {
            guard let id = item.identifier?.rawValue else { continue }
            let str = try? await item.load(.stringValue)
            let num = try? await item.load(.numberValue)
            values[id] = str ?? num?.stringValue ?? "?"
        }
        let info = try await VideoInfo.probe(url)
        return Description(tracks: tracks, keys: Set(values.keys), values: values, dv: info.hasDolbyVision)
    }
}
