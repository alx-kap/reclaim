import Foundation
import Testing
@testable import ReclaimCore

private let us = Locale(identifier: "en_US")

@Test(arguments: [
    (Int64(184_000_000_000), "184 GB"),
    (18_370_000_000, "18.4 GB"),
    (1_760_000_000, "1.76 GB"),
    (1_800_000_000, "1.8 GB"),
    (620_000_000, "620 MB"),
    (4_100_000, "4.1 MB"),
    (999_700_000_000, "1 TB"),
    (2_000_000_000_000, "2 TB"),
    (1_380_000_000_000, "1.38 TB"),
    (0, "0 KB"),
])
func shortSizes(bytes: Int64, expected: String) {
    #expect(ByteFormat.short(bytes, locale: us) == expected)
}

@Test func shortUsesLocaleDecimalSeparator() {
    #expect(ByteFormat.short(18_370_000_000, locale: Locale(identifier: "de_DE")) == "18,4 GB")
}
