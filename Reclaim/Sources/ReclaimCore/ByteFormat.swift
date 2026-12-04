import Foundation

public enum ByteFormat {
    /// "1.2 GB" style, decimal units to match how Apple reports iCloud storage.
    public static func string(_ bytes: Int64) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .decimal
        f.allowsNonnumericFormatting = false      // "0 KB", not "Zero KB"
        return f.string(fromByteCount: bytes)
    }
}
