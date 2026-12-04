import Foundation
import Photos

/// Spike S1: enumerate the whole System Photo Library with resource sizes and time it.
public enum PhotosProbe {
    public static func requestAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    public static func run(into r: SpikeReport, progress: @Sendable (Int, Int) -> Void = { _, _ in }) {
        r.section("S1 — PhotoKit sizes")
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        r.add("Authorization: \(status.rawValue) (3 = authorized, 4 = limited)")
        guard status == .authorized || status == .limited else { return }

        // Counts with different fetch options.
        let plain = PHAsset.fetchAssets(with: nil).count
        let opts = PHFetchOptions()
        opts.includeAllBurstAssets = true
        opts.includeHiddenAssets = true
        let withBurstHidden = PHAsset.fetchAssets(with: opts).count
        let all = PHFetchOptions()
        all.includeAllBurstAssets = true
        all.includeHiddenAssets = true
        all.includeAssetSourceTypes = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        let clock = ContinuousClock()
        let fetchStart = clock.now
        let assets = PHAsset.fetchAssets(with: all)
        let total = assets.count
        let fetchTime = clock.now - fetchStart
        r.add("Count, default options: \(plain)")
        r.add("Count, + includeAllBurstAssets + includeHiddenAssets: \(withBurstHidden)")
        r.add("Count, + includeAssetSourceTypes [userLibrary, cloudShared, iTunesSynced]: \(total)")
        r.add("Fetch time: \(SpikeReport.secs(fetchTime))")

        var byMedia: [String: Tally] = [:]
        var bySource: [String: Tally] = [:]
        var zeroByType: [Int: Int] = [:]
        var zeroLocal = 0
        var byResourceType: [Int: Tally] = [:]
        var localByType: [Int: Tally] = [:]
        var remoteByType: [Int: Tally] = [:]
        var unknownLocality = 0
        var missingSize = Tally()       // resources where fileSize is nil
        var zeroSize = 0
        var assetsNoResources = 0
        var hidden = 0, favorite = 0, edited = 0, burstMembers = 0, burstRepresentatives = 0
        var burstUnpicked = Tally(), burstUserPick = Tally(), burstAutoPick = Tally()
        var subtypes: [String: Tally] = [:]
        var grand: Int64 = 0

        let enumStart = clock.now
        var i = 0
        let chunk = 500
        while i < total {
            autoreleasepool {
                let end = min(i + chunk, total)
                for idx in i..<end {
                    let asset = assets.object(at: idx)
                    let resources = PHAssetResource.assetResources(for: asset)
                    if resources.isEmpty { assetsNoResources += 1 }
                    var assetBytes: Int64 = 0
                    for res in resources {
                        let t = res.type.rawValue
                        guard let b = ResourceSize.bytes(of: res) else {
                            missingSize.add(0); continue
                        }
                        if b == 0 { zeroSize += 1; zeroByType[t, default: 0] += 1; if ResourceSize.isLocal(res) == true { zeroLocal += 1 } }
                        assetBytes += b
                        byResourceType[t, default: Tally()].add(b)
                        switch ResourceSize.isLocal(res) {
                        case true?: localByType[t, default: Tally()].add(b)
                        case false?: remoteByType[t, default: Tally()].add(b)
                        case nil: unknownLocality += 1
                        }
                    }
                    grand += assetBytes
                    byMedia[mediaName(asset.mediaType), default: Tally()].add(assetBytes)
                    bySource[sourceName(asset.sourceType), default: Tally()].add(assetBytes)
                    if asset.isHidden { hidden += 1 }
                    if asset.isFavorite { favorite += 1 }
                    if asset.hasAdjustments { edited += 1 }
                    if asset.burstIdentifier != nil {
                        burstMembers += 1
                        let sel = asset.burstSelectionTypes
                        if sel.contains(.userPick) { burstUserPick.add(assetBytes) }
                        else if sel.contains(.autoPick) { burstAutoPick.add(assetBytes) }
                        else { burstUnpicked.add(assetBytes) }
                        if asset.representsBurst { burstRepresentatives += 1 }
                    }
                    let st = asset.mediaSubtypes
                    let named: [(String, PHAssetMediaSubtype)] = [
                        ("Live Photo", .photoLive), ("Screenshot", .photoScreenshot),
                        ("Slo-mo", .videoHighFrameRate), ("Cinematic", .videoCinematic),
                        ("Spatial", .spatialMedia), ("Timelapse", .videoTimelapse),
                        ("Screen recording", .videoScreenRecording), ("Panorama", .photoPanorama),
                    ]
                    for (n, flag) in named where st.contains(flag) {
                        subtypes[n, default: Tally()].add(assetBytes)
                    }
                }
                progress(end, total)
                i = end
            }
        }
        let enumTime = clock.now - enumStart

        r.add("Resource enumeration time: \(SpikeReport.secs(enumTime)) (\(String(format: "%.0f", Double(total) / max(0.001, Double(enumTime.components.seconds) + Double(enumTime.components.attoseconds) / 1e18))) assets/s)")
        r.add("Total bytes (all resources): \(SpikeReport.gb(grand))")
        r.add("Assets without resources: \(assetsNoResources)")
        r.add("Resources with no fileSize value: \(missingSize.count); with fileSize 0: \(zeroSize)")
        r.add("Resources with unknown locality: \(unknownLocality)")
        r.add("")
        r.add("By media type:")
        for (k, v) in byMedia.sorted(by: { $0.value.bytes > $1.value.bytes }) { r.add("  \(k): \(v.text)") }
        r.add("By source type: " + bySource.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value.text)" }.joined(separator: "; "))
        r.add("fileSize 0 and locally available: \(zeroLocal)")
        r.add("fileSize 0 by resource type: " + zeroByType.sorted { $0.key < $1.key }.map { "\(resourceName($0.key)) \($0.value)" }.joined(separator: ", "))
        r.add("PHAssetResource selectors mentioning local/avail/cloud: \(resourceSelectors())")
        r.add("Hidden \(hidden), favorite \(favorite), edited \(edited), in a burst \(burstMembers)")
        r.add("Burst frames: user-picked \(burstUserPick.text); auto-picked only \(burstAutoPick.text); no pick \(burstUnpicked.text); representsBurst=true on \(burstRepresentatives)")
        r.add("")
        r.add("By resource type (all | on this Mac | iCloud only):")
        for (t, v) in byResourceType.sorted(by: { $0.value.bytes > $1.value.bytes }) {
            let l = localByType[t] ?? Tally(), rem = remoteByType[t] ?? Tally()
            r.add("  \(resourceName(t)): \(v.text) | \(l.text) | \(rem.text)")
        }
        r.add("")
        r.add("Subtypes:")
        for (k, v) in subtypes.sorted(by: { $0.value.bytes > $1.value.bytes }) { r.add("  \(k): \(v.text)") }
    }

    /// Lists PHAssetResource instance methods that might tell whether a file is on this Mac.
    static func resourceSelectors() -> String {
        var count: UInt32 = 0
        guard let methods = class_copyMethodList(PHAssetResource.self, &count) else { return "none" }
        defer { free(methods) }
        let names = (0..<Int(count)).map { NSStringFromSelector(method_getName(methods[$0])) }
        let hits = names.filter { n in ["local", "avail", "cloud", "size"].contains { n.lowercased().contains($0) } }
        return hits.sorted().joined(separator: ", ")
    }

    static func mediaName(_ t: PHAssetMediaType) -> String {
        switch t {
        case .image: "image"; case .video: "video"; case .audio: "audio"
        default: "unknown(\(t.rawValue))"
        }
    }

    static func sourceName(_ s: PHAssetSourceType) -> String {
        var parts: [String] = []
        if s.contains(.typeUserLibrary) { parts.append("userLibrary") }
        if s.contains(.typeCloudShared) { parts.append("cloudShared") }
        if s.contains(.typeiTunesSynced) { parts.append("iTunesSynced") }
        let known: PHAssetSourceType = [.typeUserLibrary, .typeCloudShared, .typeiTunesSynced]
        let rest = s.rawValue & ~known.rawValue
        if rest != 0 { parts.append("other(\(rest))") }
        return parts.isEmpty ? "none" : parts.joined(separator: "+")
    }

    static func resourceName(_ raw: Int) -> String {
        let names: [Int: String] = [
            1: "photo", 2: "video", 3: "audio", 4: "alternatePhoto", 5: "fullSizePhoto",
            6: "fullSizeVideo", 7: "adjustmentData", 8: "adjustmentBasePhoto", 9: "pairedVideo",
            10: "fullSizePairedVideo", 11: "adjustmentBasePairedVideo", 12: "adjustmentBaseVideo",
            19: "photoProxy",
        ]
        return names[raw] ?? "type\(raw)"
    }
}
