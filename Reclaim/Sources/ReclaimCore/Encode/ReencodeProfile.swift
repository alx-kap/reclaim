import Foundation

/// What gets re-encoded and how (ARCHITECTURE.md → Video re-encoding; decided 2026-12-04).
/// HEVC hardware encode at VideoToolbox constant quality; 4K and 1080p only.
public enum ReencodeProfile {
    public enum Resolution: String, Sendable, CaseIterable {
        case uhd4K = "4K", hd1080 = "1080p", hd720 = "720p", sd = "SD"

        /// Classifies by the long edge so portrait and landscape videos land in the same class.
        public init(width: Int, height: Int) {
            let long = max(width, height)
            switch long {
            case 3_500...: self = .uhd4K
            case 1_800...: self = .hd1080
            case 1_200...: self = .hd720
            default: self = .sd
            }
        }

        /// 720p and SD are not re-encoded: quality loss was visible and the saving is ~3 GB (author, 2026-12-04).
        public var isSupported: Bool { self == .uhd4K || self == .hd1080 }
    }

    /// Quality presets the user picks per batch, and per video. Values are tested encoder steps
    /// (the quality value is quantized: 0.475 encodes the same as 0.50), not interpolations.
    public enum Preset: String, Sendable, CaseIterable, Identifiable {
        case small, balanced, high
        public var id: String { rawValue }

        public var title: String {
            switch self { case .small: "Small"; case .balanced: "Balanced"; case .high: "High quality" }
        }

        /// `AVVideoQualityKey` value.
        public var quality: Double {
            switch self { case .small: 0.45; case .balanced: 0.50; case .high: 0.55 }
        }

        /// Mean output/input ratio measured on 4 real videos per class (2026-12-04 sweep), rounded
        /// up. Only for library-wide estimates; a per-video estimate needs a sample encode, since
        /// single videos ranged from 0.12 to 0.93.
        public func expectedRatio(_ resolution: Resolution) -> Double? {
            switch (self, resolution) {
            case (.small, .uhd4K): 0.33
            case (.small, .hd1080): 0.39
            case (.balanced, .uhd4K): 0.41
            case (.balanced, .hd1080): 0.49
            case (.high, .uhd4K): 0.63
            case (.high, .hd1080): 0.76
            default: nil
            }
        }
    }
}
