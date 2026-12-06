import Foundation

/// How full iCloud is, worked out without asking the person for anything. Apple has no API for
/// the plan size or the per-app figures (ARCHITECTURE.md → iCloud quota), but it does tell us the
/// free space (`ICloudQuota`), and iCloud plans come in a few fixed sizes. The plan is the
/// smallest size that holds what Reclaim measured plus the free space; used space is plan − free.
/// An estimate: Reclaim's measurements differ a little from Apple's own figures.
public struct ICloudUsage: Equatable, Sendable {
    public var planBytes: Int64
    public var usedBytes: Int64
    public var freeBytes: Int64
    public var photosBytes: Int64
    public var messagesBytes: Int64
    /// Used space that is neither Photos nor Messages (backups, iCloud Drive, other apps).
    public var otherBytes: Int64

    /// iCloud+ plan sizes, decimal (Apple's figures). The free 5 GB tier comes first.
    public static let planSizes: [Int64] = [5, 50, 200, 2_000, 6_000, 12_000].map { $0 * 1_000_000_000 }

    public static func estimate(freeBytes: Int64, photosBytes: Int64, messagesBytes: Int64,
                                knownPlanBytes: Int64? = nil) -> ICloudUsage? {
        let measured = photosBytes + messagesBytes
        let plan = knownPlanBytes ?? planSizes.first { $0 >= freeBytes + measured }
        guard let plan, plan >= freeBytes else { return nil }
        let used = plan - freeBytes
        return ICloudUsage(planBytes: plan, usedBytes: used, freeBytes: freeBytes,
                           photosBytes: photosBytes, messagesBytes: messagesBytes,
                           otherBytes: max(used - measured, 0))
    }
}
