import Contacts
import Foundation
import NimbraCore

/// The demo's Apple Contacts: the user's own card, and cards for people the demo writes
/// with, two of them with a photo drawn in code.
nonisolated extension SampleData {
    /// The photos on the cards (the Apple Contacts source), by address.
    static let systemContactPhotos: [String: SamplePicture] = [
        elena.email: SamplePicture(color: 0xBE123C, mark: .person),
        ana.email: SamplePicture(color: 0xB45309, mark: .person),
    ]

    static func systemContacts(myAddresses: Set<String>) -> [SystemContact] {
        [
            card("sample-card-luan", given: "Luan", family: "Gjokaj", emails: [(work.email, "Work"), (personal.email, "Home")], myAddresses: myAddresses),
            card(
                "sample-card-elena", given: "Elena", family: "Brooks", organization: "Northwind Studio", emails: [(elena.email, "Work")],
                myAddresses: myAddresses
            ),
            card(
                "sample-card-ana", given: "Ana", family: "Petrović", organization: "Northwind Studio", emails: [(ana.email, "Work")],
                myAddresses: myAddresses
            ),
            card("sample-card-jordan", given: "Jordan", family: "Pike", nickname: "Jo", emails: [(jordan.email, "Work")], myAddresses: myAddresses),
            card("sample-card-joana", given: "Joana", family: "Silva", organization: "Riangle", emails: [(joana.email, "Work")], myAddresses: myAddresses),
        ].compactMap(\.self)
    }

    #if DEBUG
    /// What iOS allows of the demo's cards for a screenshot: `-AppleContacts
    /// not-determined|limited|denied|restricted` (else all of them).
    static func appleContactsAccess(named name: String?) -> CNAuthorizationStatus {
        switch name {
        case "not-determined": .notDetermined
        case "limited": .limited
        case "denied": .denied
        case "restricted": .restricted
        default: .authorized
        }
    }
    #endif

    private static func card(
        _ identifier: String, given: String, family: String, nickname: String = "", organization: String = "",
        emails: [(address: String, label: String)], myAddresses: Set<String>
    ) -> SystemContact? {
        SystemContact.card(
            identifier: identifier, name: "\(given) \(family)", given: given, family: family, nickname: nickname, organization: organization,
            emails: emails.map { ContactEmail(address: $0.address, label: $0.label) },
            thumbnail: emails.lazy.compactMap { systemContactPhotos[$0.address] }.first?.png(pixels: 128),
            myAddresses: myAddresses
        )
    }
}
