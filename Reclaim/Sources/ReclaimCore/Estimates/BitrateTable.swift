import Foundation

/// HEVC target bitrates for re-encoding (ARCHITECTURE.md → Video re-encoding). Unverified
/// starting points; M3 tunes them on real samples.
public enum BitrateTable {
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
    }

    public enum Preset: String, Sendable, CaseIterable {
        case visuallyLossless, balanced, small
        var factor: Double {
            switch self { case .visuallyLossless: 1.6; case .balanced: 1.0; case .small: 0.6 }
        }
    }

    /// Balanced targets in bits per second, (≤ 30 fps, 60 fps).
    static let balanced: [Resolution: (Double, Double)] = [
        .uhd4K: (12_000_000, 18_000_000),
        .hd1080: (5_000_000, 8_000_000),
        .hd720: (3_000_000, 3_000_000),
        .sd: (1_500_000, 1_500_000),
    ]

    /// Target video bitrate. PhotoKit doesn't expose frame rate, so with `fps` nil we assume
    /// 60 fps — the higher target, which keeps the savings estimate conservative.
    public static func target(_ resolution: Resolution, fps: Double? = nil, preset: Preset = .balanced) -> Double {
        let (low, high) = balanced[resolution]!
        let base = (fps ?? 60) > 31 ? high : low
        return base * preset.factor
    }
}
