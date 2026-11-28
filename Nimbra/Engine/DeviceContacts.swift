import Contacts
import Foundation
import NimbraCore
import Synchronization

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
        // The block may be `@Sendable` in a later SDK: what it collects sits behind a lock
        // rather than in captured `var`s, and the class method stands in for a formatter.
        let collected = Collected()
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
                let prepared = contact.thumbnailImageData.flatMap(ContactThumbnail.prepared)
                let identifier = contact.identifier
                let name = CNContactFormatter.string(from: contact, style: .fullName) ?? ""
                let given = contact.givenName
                let family = contact.familyName
                let nickname = contact.nickname
                let organization = contact.organizationName
                let isFull = collected.state.withLock { state in
                    var thumbnail = prepared
                    if let bytes = thumbnail?.count {
                        if state.thumbnailBytes + bytes <= mostThumbnailBytes {
                            state.thumbnailBytes += bytes
                        } else {
                            thumbnail = nil
                        }
                    }
                    let card = SystemContact.card(
                        identifier: identifier, name: name, given: given, family: family, nickname: nickname,
                        organization: organization, emails: emails, thumbnail: thumbnail, myAddresses: myAddresses
                    )
                    if let card { state.cards.append(card) }
                    return state.cards.count >= mostCards
                }
                if isFull { stop.pointee = true }
            }
        }
        return collected.state.withLock { $0.cards }
    }

    /// What a read has gathered so far.
    private nonisolated struct Gathered: Sendable {
        var cards: [SystemContact] = []
        var thumbnailBytes = 0
    }

    private nonisolated final class Collected: Sendable {
        let state = Mutex(Gathered())
    }
}
