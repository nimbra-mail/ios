import Contacts
import NimbraCore

/// The demo's Apple Contacts (`SampleData.systemContacts`), allowed from the start: the
/// previews, the demo launch and the tests' host never read the iPhone's.
nonisolated struct SampleContactSource: ContactSource {
    var access: CNAuthorizationStatus = .authorized

    func status() -> CNAuthorizationStatus { access }

    func requestAccess() async throws -> Bool { ContactsAccess(access).canRead }

    func cards(myAddresses: Set<String>) async throws -> [SystemContact] {
        ContactsAccess(access).canRead ? SampleData.systemContacts(myAddresses: myAddresses) : []
    }
}
