import Foundation

/// Plain-text report builder for the M1 spikes. Aggregates only: no names, paths or handles,
/// so reports can be pasted into docs or issues.
public final class SpikeReport: @unchecked Sendable {
    public private(set) var lines: [String] = []
    public init() {}
    public func add(_ line: String = "") { lines.append(line) }
    public func section(_ title: String) { lines.append(""); lines.append("## \(title)") }
    public var text: String { lines.joined(separator: "\n") }

    static func gb(_ bytes: Int64) -> String { ByteFormat.string(bytes) }
    static func secs(_ d: Duration) -> String {
        let s = Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
        return String(format: "%.2f s", s)
    }
}

/// Count + bytes accumulator.
struct Tally {
    var count = 0
    var bytes: Int64 = 0
    mutating func add(_ b: Int64) { count += 1; bytes += b }
    var text: String { "\(count) items, \(ByteFormat.string(bytes))" }
}
