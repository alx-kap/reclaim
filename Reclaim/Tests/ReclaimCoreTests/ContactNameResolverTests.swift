import Testing
@testable import ReclaimCore

@Test func normalizesHandles() {
    #expect(HandleNormalizer.key(for: " Ann@Example.COM ") == .email("ann@example.com"))
    #expect(HandleNormalizer.key(for: "+1 (555) 123-4567") == .phone("15551234567"))
    #expect(HandleNormalizer.key(for: "") == nil)
}

@Test func resolvesE164AgainstLocallyTypedNumbers() {
    let r = ContactNameResolver()
    r.add(handle: "(555) 123-4567", name: "Ann")          // US, typed without country code
    r.add(handle: "06 12 34 56 78", name: "Bea")          // France, trunk prefix 0
    r.add(handle: "carl@example.com", name: "Carl")
    #expect(r.name(for: "+15551234567") == "Ann")
    #expect(r.name(for: "+33612345678") == "Bea")
    #expect(r.name(for: "CARL@example.com") == "Carl")
    #expect(r.name(for: "+15550000000") == nil)
}

@Test func shortCodesMatchOnlyExactly() {
    let r = ContactNameResolver()
    r.add(handle: "72975", name: "Bank")
    #expect(r.name(for: "72975") == "Bank")
    #expect(r.name(for: "172975") == nil)
}
