import Foundation
import Photos
import Testing
@testable import ReclaimCore

// Our mirrors must match PhotoKit's raw values bit for bit, since the scanner maps by raw value.
@Test func subtypeBitsMatchPhotoKit() {
    let pairs: [(AssetSubtypes, PHAssetMediaSubtype)] = [
        (.panorama, .photoPanorama), (.hdr, .photoHDR), (.screenshot, .photoScreenshot),
        (.live, .photoLive), (.depthEffect, .photoDepthEffect), (.animation, .photoAnimation),
        (.spatial, .spatialMedia), (.streamed, .videoStreamed), (.highFrameRate, .videoHighFrameRate),
        (.timelapse, .videoTimelapse), (.screenRecording, .videoScreenRecording), (.cinematic, .videoCinematic),
    ]
    for (ours, theirs) in pairs { #expect(ours.rawValue == theirs.rawValue) }
    #expect(BurstSelection.autoPick.rawValue == PHAssetBurstSelectionType.autoPick.rawValue)
    #expect(BurstSelection.userPick.rawValue == PHAssetBurstSelectionType.userPick.rawValue)
}

@Test func resourceKindsMatchPhotoKit() {
    let pairs: [(ResourceRecord.Kind, PHAssetResourceType)] = [
        (.photo, .photo), (.video, .video), (.audio, .audio), (.alternatePhoto, .alternatePhoto),
        (.fullSizePhoto, .fullSizePhoto), (.fullSizeVideo, .fullSizeVideo), (.adjustmentData, .adjustmentData),
        (.adjustmentBasePhoto, .adjustmentBasePhoto), (.pairedVideo, .pairedVideo),
        (.fullSizePairedVideo, .fullSizePairedVideo), (.adjustmentBasePairedVideo, .adjustmentBasePairedVideo),
        (.adjustmentBaseVideo, .adjustmentBaseVideo), (.photoProxy, .photoProxy),
    ]
    for (ours, theirs) in pairs {
        #expect(ours.rawValue == theirs.rawValue)
        #expect(ResourceRecord.Kind(rawValue: theirs.rawValue) == ours)
    }
    #expect(ResourceRecord.Kind(rawValue: 16) == .other(16))
    #expect(ResourceRecord.Kind.other(110).rawValue == 110)
}

@Test func sourceMapping() {
    #expect(PhotoScanner.source(.typeUserLibrary) == .userLibrary)
    #expect(PhotoScanner.source(.typeCloudShared) == .sharedAlbum)
    #expect(PhotoScanner.source(.typeiTunesSynced) == .iTunesSynced)
    #expect(PhotoScanner.source([]) == .other)
}

private func livePhoto() -> AssetRecord {
    AssetRecord(localIdentifier: "A", mediaKind: .image, subtypes: [.live], resources: [
        ResourceRecord(kind: .photo, uti: "public.heic", filename: "IMG_1.HEIC", bytes: 2_000_000, isLocal: true),
        ResourceRecord(kind: .pairedVideo, uti: "com.apple.quicktime-movie", filename: "IMG_1.MOV", bytes: 3_000_000, isLocal: false),
        ResourceRecord(kind: .fullSizePhoto, uti: "public.heic", filename: "FullSizeRender.heic", bytes: 0, isLocal: false),
    ])
}

@Test func zeroBytesMeansUnknown() {
    let a = livePhoto()
    #expect(a.resources[2].bytes == nil)
    #expect(a.unknownSizeCount == 1)
    #expect(a.knownBytes == 5_000_000)
    #expect(a.localBytes == 2_000_000)
    #expect(a.bytes(of: .pairedVideo) == 3_000_000)
    #expect(a.primaryUTI == "public.heic")
}

@Test func protectedItemsAreNeverAutoSelected() {
    let a = livePhoto()
    #expect(!a.isProtectedFromAutoSelection)
    for change in [{ (x: inout AssetRecord) in x.isFavorite = true }, { $0.isHidden = true },
                   { $0.hasAdjustments = true }, { $0.userAlbumCount = 1 }] {
        var b = a
        change(&b)
        #expect(b.isProtectedFromAutoSelection)
    }
}

@Test func recordsRoundTripThroughCodable() throws {
    let a = livePhoto()
    let data = try JSONEncoder().encode(a)
    #expect(try JSONDecoder().decode(AssetRecord.self, from: data) == a)
    let other = ResourceRecord(kind: .other(16), uti: "x", filename: "y", bytes: 1, isLocal: nil)
    #expect(try JSONDecoder().decode(ResourceRecord.self, from: JSONEncoder().encode(other)) == other)
}

@Test func editArtifacts() {
    #expect(ResourceRecord.Kind.fullSizeVideo.isEditArtifact)
    #expect(ResourceRecord.Kind.adjustmentData.isEditArtifact)
    #expect(!ResourceRecord.Kind.pairedVideo.isEditArtifact)
    #expect(!ResourceRecord.Kind.other(16).isEditArtifact)
}
