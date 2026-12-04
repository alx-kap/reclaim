import Contacts
import Foundation

/// Maps Messages handles to contact names. Contacts access is optional: without it every
/// lookup returns nil and the UI shows the raw handle.
public final class ContactNameResolver: @unchecked Sendable {
    private var emails: [String: String] = [:]
    private var phonesExact: [String: String] = [:]
    private var phonesSuffix: [String: String] = [:]
    public private(set) var contactCount = 0

    public init() {}

    public static var authorizationStatus: CNAuthorizationStatus {
        CNContactStore.authorizationStatus(for: .contacts)
    }

    public static func requestAccess() async -> Bool {
        (try? await CNContactStore().requestAccess(for: .contacts)) ?? false
    }

    /// Loads every contact's phones and emails into in-memory lookup tables.
    public func load(store: CNContactStore = CNContactStore()) throws {
        let keys: [CNKeyDescriptor] = [
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
            CNContactOrganizationNameKey as CNKeyDescriptor,
            CNContactPhoneNumbersKey as CNKeyDescriptor,
            CNContactEmailAddressesKey as CNKeyDescriptor,
        ]
        let request = CNContactFetchRequest(keysToFetch: keys)
        var count = 0
        try store.enumerateContacts(with: request) { contact, _ in
            count += 1
            let name = CNContactFormatter.string(from: contact, style: .fullName)
                ?? (contact.organizationName.isEmpty ? nil : contact.organizationName)
            guard let name else { return }
            for email in contact.emailAddresses {
                self.add(handle: email.value as String, name: name)
            }
            for phone in contact.phoneNumbers {
                self.add(handle: phone.value.stringValue, name: name)
            }
        }
        contactCount = count
    }

    /// Adds one handle → name pair. First name wins on collisions. Public for tests.
    public func add(handle: String, name: String) {
        switch HandleNormalizer.key(for: handle) {
        case .email(let e): if emails[e] == nil { emails[e] = name }
        case .phone(let d):
            if phonesExact[d] == nil { phonesExact[d] = name }
            if d.count >= HandleNormalizer.suffixLength {
                let s = String(d.suffix(HandleNormalizer.suffixLength))
                if phonesSuffix[s] == nil { phonesSuffix[s] = name }
            }
        case nil: break
        }
    }

    public func name(for handle: String) -> String? {
        switch HandleNormalizer.key(for: handle) {
        case .email(let e): return emails[e]
        case .phone(let d):
            if let n = phonesExact[d] { return n }
            guard d.count >= HandleNormalizer.suffixLength else { return nil }
            return phonesSuffix[String(d.suffix(HandleNormalizer.suffixLength))]
        case nil: return nil
        }
    }
}
