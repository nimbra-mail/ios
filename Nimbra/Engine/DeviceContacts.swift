import Contacts
import Foundation
import NimbraCore

/// The iPhone's Apple Contacts. A `CNContactStore` is made for each use, where it is used:
/// it is not `Sendable`, and making one is cheap.
nonisolated struct DeviceContacts: ContactSource {
    /// The engine keeps this many cards, and this many bytes of thumbnails in all.
    static let mostCards = 50_000
    static let mostThumbnailBytes = 64 * 1024 * 1024

    func status() -> CNAuthorizationStatus {
        CNContactStore.authorizationStatus(for: .contacts)
    }

    func requestAccess() async throws -> Bool {
        let store = CNContactStore()
        return try await store.requestAccess(for: .contacts)
    }

    /// The store is read on an engine thread: the read blocks until every card is through.
    func cards(myAddresses: Set<String>) async throws -> [SystemContact] {
        try await BlockingWork.run { try Self.read(myAddresses: myAddresses) }
    }

    private static var keys: [any CNKeyDescriptor] {
        [
            CNContactIdentifierKey as NSString,
            CNContactGivenNameKey as NSString,
            CNContactFamilyNameKey as NSString,
            CNContactNicknameKey as NSString,
            CNContactOrganizationNameKey as NSString,
            CNContactEmailAddressesKey as NSString,
            CNContactThumbnailImageDataKey as NSString,
            CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
        ]
    }

    private static func read(myAddresses: Set<String>) throws -> [SystemContact] {
        let store = CNContactStore()
        let request = CNContactFetchRequest(keysToFetch: keys)
        let formatter = CNContactFormatter()
        formatter.style = .fullName
        var cards: [SystemContact] = []
        var thumbnailBytes = 0
        try store.enumerateContacts(with: request) { contact, stop in
            // Thumbnails and their conversion leave autoreleased objects behind; tens of
            // thousands of cards would hold them all until the read ends.
            autoreleasepool {
                let emails = contact.emailAddresses.map { email in
                    ContactEmail(
                        address: email.value as String,
                        label: email.label.map { CNLabeledValue<NSString>.localizedString(forLabel: $0) } ?? ""
                    )
                }
                guard !emails.isEmpty else { return }
                var thumbnail = contact.thumbnailImageData.flatMap(ContactThumbnail.prepared)
                if let bytes = thumbnail?.count {
                    if thumbnailBytes + bytes <= mostThumbnailBytes {
                        thumbnailBytes += bytes
                    } else {
                        thumbnail = nil
                    }
                }
                let card = SystemContact.card(
                    identifier: contact.identifier, name: formatter.string(from: contact) ?? "",
                    given: contact.givenName, family: contact.familyName, nickname: contact.nickname,
                    organization: contact.organizationName, emails: emails, thumbnail: thumbnail, myAddresses: myAddresses
                )
                if let card { cards.append(card) }
                if cards.count >= mostCards { stop.pointee = true }
            }
        }
        return cards
    }
}
