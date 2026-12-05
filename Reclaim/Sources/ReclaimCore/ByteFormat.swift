import Foundation

public enum ByteFormat {
    /// "1.2 GB" style, decimal units to match how Apple reports iCloud storage.
    public static func string(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .decimal
        f.allowsNonnumericFormatting = false      // "0 KB", not "Zero KB"
        f.allowedUnits = [.useKB, .useMB, .useGB, .useTB]
        return f.string(fromByteCount: bytes)
    }

    /// The UI's one rounding rule: at most three significant digits, trailing zeros dropped,
    /// decimal units. "184 GB", "18.4 GB", "1.76 GB", "1.8 GB", "620 MB", "2 TB".
    public static func short(_ bytes: Int64, locale: Locale = .current) -> String {
        let units: [(scale: Double, name: String)] = [(1e3, "KB"), (1e6, "MB"), (1e9, "GB"), (1e12, "TB")]
        let b = Double(max(0, bytes))
        var i = units.lastIndex { b >= $0.scale } ?? 0
        while true {
            let v = b / units[i].scale
            let digits = v >= 100 ? 0 : v >= 10 ? 1 : 2
            let p = pow(10, Double(digits))
            let rounded = (v * p).rounded() / p
            if rounded >= 1000, i < units.count - 1 { i += 1; continue }
            let number = rounded.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(locale))
            return "\(number) \(units[i].name)"
        }
    }
}
