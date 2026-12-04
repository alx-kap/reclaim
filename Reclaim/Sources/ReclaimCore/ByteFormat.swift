import Foundation

public enum ByteFormat {
    /// "1.2 GB" style, decimal units to match how Apple reports iCloud storage.
    public static func string(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .decimal)
    }
}
