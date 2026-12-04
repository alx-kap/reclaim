import Foundation

/// Normalizes Messages handles (phone numbers, emails) so they can be matched against Contacts.
///
/// chat.db usually stores phones in E.164 ("+15551234567") while Contacts stores whatever the
/// user typed ("(555) 123-4567", "0612 345 678"). Without a phone-number library we match on
/// digits: full digits first, then the last 9 digits, which absorbs country/trunk prefixes
/// (+1 vs 1 vs none, +33 vs 0) at a small risk of collisions between countries.
public enum HandleNormalizer {
    public static let suffixLength = 9

    public enum Key: Hashable, Sendable {
        case email(String)
        case phone(String)  // digits only
    }

    public static func key(for handle: String) -> Key? {
        let trimmed = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("@") {
            return trimmed.isEmpty ? nil : .email(trimmed.lowercased())
        }
        let digits = trimmed.filter(\.isASCII).filter(\.isNumber)
        // Short codes (e.g. 5-6 digit bank SMS senders) are kept as-is.
        return digits.isEmpty ? nil : .phone(digits)
    }
}
