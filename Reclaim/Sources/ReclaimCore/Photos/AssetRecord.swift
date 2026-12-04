import Foundation

/// One asset in the System Photo Library, as read by `PhotoScanner`. Plain data, no PhotoKit
/// types, so it can be stored in the index and unit-tested.
public struct AssetRecord: Sendable, Hashable, Codable {
    public enum MediaKind: Int, Sendable, Codable { case unknown = 0, image = 1, video = 2, audio = 3 }

    /// Where the asset comes from. Shared Album items don't belong to the user's library.
    public enum Source: String, Sendable, Codable {
        case userLibrary, sharedAlbum, iTunesSynced, other
    }

    public var localIdentifier: String
    public var mediaKind: MediaKind
    public var subtypes: AssetSubtypes
    public var source: Source
    public var burstIdentifier: String?
    public var burstSelection: BurstSelection
    public var representsBurst: Bool
    public var isFavorite: Bool
    public var isHidden: Bool
    public var hasAdjustments: Bool
    public var creationDate: Date?
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var duration: TimeInterval
    /// Number of regular user albums (incl. albums inside folders) that contain the asset.
    public var userAlbumCount: Int
    public var resources: [ResourceRecord]

    public init(localIdentifier: String, mediaKind: MediaKind, subtypes: AssetSubtypes = [],
                source: Source = .userLibrary, burstIdentifier: String? = nil,
                burstSelection: BurstSelection = [], representsBurst: Bool = false,
                isFavorite: Bool = false, isHidden: Bool = false, hasAdjustments: Bool = false,
                creationDate: Date? = nil, pixelWidth: Int = 0, pixelHeight: Int = 0,
                duration: TimeInterval = 0, userAlbumCount: Int = 0, resources: [ResourceRecord] = []) {
        self.localIdentifier = localIdentifier
        self.mediaKind = mediaKind
        self.subtypes = subtypes
        self.source = source
        self.burstIdentifier = burstIdentifier
        self.burstSelection = burstSelection
        self.representsBurst = representsBurst
        self.isFavorite = isFavorite
        self.isHidden = isHidden
        self.hasAdjustments = hasAdjustments
        self.creationDate = creationDate
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.duration = duration
        self.userAlbumCount = userAlbumCount
        self.resources = resources
    }

    /// Sum of all resources whose size is known.
    public var knownBytes: Int64 { resources.reduce(0) { $0 + ($1.bytes ?? 0) } }
    /// Resources PhotoKit reported as 0 bytes (seen only on iCloud-only resources; see ARCHITECTURE.md S1).
    public var unknownSizeCount: Int { resources.filter { $0.bytes == nil }.count }
    public func bytes(of kind: ResourceRecord.Kind) -> Int64 {
        resources.filter { $0.kind == kind }.reduce(0) { $0 + ($1.bytes ?? 0) }
    }
    /// Bytes of every resource that is on this Mac.
    public var localBytes: Int64 { resources.filter { $0.isLocal == true }.reduce(0) { $0 + ($1.bytes ?? 0) } }

    /// Favorites, hidden, edited and album items may be offered but never pre-selected (CLAUDE.md).
    public var isProtectedFromAutoSelection: Bool {
        isFavorite || isHidden || hasAdjustments || userAlbumCount > 0
    }

    /// The primary resource's UTI (photo for images, video for videos).
    public var primaryUTI: String? {
        let kind: ResourceRecord.Kind = mediaKind == .video ? .video : .photo
        return resources.first { $0.kind == kind }?.uti
    }
}

public struct ResourceRecord: Sendable, Hashable, Codable {
    /// Mirrors `PHAssetResourceType` raw values; unknown values are kept as `.other(raw)`.
    public enum Kind: Sendable, Hashable, Codable {
        case photo, video, audio, alternatePhoto, fullSizePhoto, fullSizeVideo, adjustmentData,
             adjustmentBasePhoto, pairedVideo, fullSizePairedVideo, adjustmentBasePairedVideo,
             adjustmentBaseVideo, photoProxy
        case other(Int)

        static let table: [(Int, Kind)] = [
            (1, .photo), (2, .video), (3, .audio), (4, .alternatePhoto), (5, .fullSizePhoto),
            (6, .fullSizeVideo), (7, .adjustmentData), (8, .adjustmentBasePhoto), (9, .pairedVideo),
            (10, .fullSizePairedVideo), (11, .adjustmentBasePairedVideo), (12, .adjustmentBaseVideo),
            (19, .photoProxy),
        ]

        public init(rawValue: Int) {
            self = Self.table.first { $0.0 == rawValue }?.1 ?? .other(rawValue)
        }

        public var rawValue: Int {
            if case .other(let r) = self { return r }
            return Self.table.first { $0.1 == self }!.0
        }

        /// Edited renders and edit data, stored next to the original.
        public var isEditArtifact: Bool {
            switch self {
            case .fullSizePhoto, .fullSizeVideo, .fullSizePairedVideo, .adjustmentData,
                 .adjustmentBasePhoto, .adjustmentBasePairedVideo, .adjustmentBaseVideo: true
            default: false
            }
        }
    }

    public var kind: Kind
    public var uti: String
    public var filename: String
    /// nil when PhotoKit reports 0 (size unknown), never 0.
    public var bytes: Int64?
    /// nil when PhotoKit doesn't say.
    public var isLocal: Bool?

    public init(kind: Kind, uti: String, filename: String, bytes: Int64?, isLocal: Bool?) {
        self.kind = kind
        self.uti = uti
        self.filename = filename
        self.bytes = bytes.flatMap { $0 > 0 ? $0 : nil }
        self.isLocal = isLocal
    }
}

/// Mirrors `PHAssetMediaSubtype` bit values.
public struct AssetSubtypes: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let panorama = AssetSubtypes(rawValue: 1 << 0)
    public static let hdr = AssetSubtypes(rawValue: 1 << 1)
    public static let screenshot = AssetSubtypes(rawValue: 1 << 2)
    public static let live = AssetSubtypes(rawValue: 1 << 3)
    public static let depthEffect = AssetSubtypes(rawValue: 1 << 4)
    public static let animation = AssetSubtypes(rawValue: 1 << 6)
    public static let spatial = AssetSubtypes(rawValue: 1 << 10)
    public static let streamed = AssetSubtypes(rawValue: 1 << 16)
    public static let highFrameRate = AssetSubtypes(rawValue: 1 << 17)
    public static let timelapse = AssetSubtypes(rawValue: 1 << 18)
    public static let screenRecording = AssetSubtypes(rawValue: 1 << 19)
    public static let cinematic = AssetSubtypes(rawValue: 1 << 21)
}

/// Mirrors `PHAssetBurstSelectionType` bit values.
public struct BurstSelection: OptionSet, Sendable, Hashable, Codable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let autoPick = BurstSelection(rawValue: 1 << 0)
    public static let userPick = BurstSelection(rawValue: 1 << 1)
}
