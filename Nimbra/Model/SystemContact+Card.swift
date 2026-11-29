import Foundation
import NimbraCore

/// A card from Contacts, as the engine takes it.
nonisolated extension SystemContact {
    /// The engine keeps this many addresses of a card, in the card's order.
    static let mostAddresses = 10

    /// The card with its addresses trimmed, empty ones left out and the rest cut to
    /// `mostAddresses`; nil when no address is left, as the engine has no use for it.
    ///
    /// iOS has no "My Card" for apps (`unifiedMeContactWithKeys` is macOS only), so the
    /// user's own card is the one that has one of their accounts' addresses.
    static func card(
        identifier: String, name: String, given: String, family: String, nickname: String, organization: String,
        emails: [ContactEmail], thumbnail: Data?, myAddresses: Set<String>
    ) -> SystemContact? {
        let addresses = Array(
            emails
                .map { ContactEmail(address: $0.address.trimmingCharacters(in: .whitespacesAndNewlines), label: $0.label) }
                .filter { !$0.address.isEmpty }
                .prefix(mostAddresses)
        )
        guard !addresses.isEmpty else { return nil }
        return SystemContact(
            identifier: identifier, name: name, given: given, family: family, nickname: nickname, organization: organization,
            emails: addresses, thumbnail: thumbnail,
            isMe: addresses.contains { myAddresses.contains(normalized($0.address)) }
        )
    }

    /// An address as the accounts' are compared with a card's.
    static func normalized(_ address: String) -> String {
        address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
