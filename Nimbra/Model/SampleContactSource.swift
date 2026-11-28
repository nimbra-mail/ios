import Contacts
import NimbraCore
import Synchronization

/// The demo's Apple Contacts (`SampleData.systemContacts`), allowed from the start unless
/// the demo asks for another state: the previews, the demo launch and the tests' host never
/// read the iPhone's. Asking, when never asked, allows them all.
nonisolated final class SampleContactSource: ContactSource {
    private let access: Mutex<CNAuthorizationStatus>

    init(access: CNAuthorizationStatus = .authorized) {
        self.access = Mutex(access)
    }

    func status() -> CNAuthorizationStatus { access.withLock { $0 } }

    func requestAccess() async throws -> Bool {
        access.withLock { access in
            if access == .notDetermined { access = .authorized }
            return ContactsAccess(access).canRead
        }
    }

    func cards(myAddresses: Set<String>) async throws -> [SystemContact] {
        ContactsAccess(status()).canRead ? SampleData.systemContacts(myAddresses: myAddresses) : []
    }
}
