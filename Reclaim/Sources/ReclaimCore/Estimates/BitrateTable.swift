import Foundation

/// Legacy fixed average-bitrate targets, kept only as the baseline in the calibration and
/// encoder-comparison spikes. Replaced by constant quality (`ReencodeProfile`) on 2026-12-04:
/// it gave larger files with worse worst-case quality (ARCHITECTURE.md → Verified).
public enum BitrateTable {
    public typealias Resolution = ReencodeProfile.Resolution

    /// Targets in bits per second, (≤ 30 fps, 60 fps).
    static let targets: [Resolution: (Double, Double)] = [
        .uhd4K: (12_000_000, 18_000_000),
        .hd1080: (5_000_000, 8_000_000),
        .hd720: (3_000_000, 3_000_000),
        .sd: (1_500_000, 1_500_000),
    ]

    /// With `fps` nil, assumes 60 fps.
    public static func target(_ resolution: Resolution, fps: Double? = nil) -> Double {
        let (low, high) = targets[resolution]!
        return (fps ?? 60) > 31 ? high : low
    }
}
