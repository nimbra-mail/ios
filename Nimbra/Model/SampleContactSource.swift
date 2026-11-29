import Contacts
import NimbraCore
import Synchronization

/// The demo's Apple Contacts (`SampleData.systemContacts`): the previews, the demo launch
/// and the tests' host never read the iPhone's. Asking, when never asked, allows them all.
nonisolated final class SampleContactSource: ContactSource {
    /// What the demo shows in Settings › Privacy & Security (`-AppleContacts`).
    nonisolated enum Demo: String, Sendable {
        /// Never turned on, never asked: as for everyone at first.
        case off
        /// On and allowed.
        case on
        /// Refused in iOS Settings.
        case denied
        /// On, but the cards could not be read.
        case failed
        /// On with the cards the person chose.
        case limited

        /// The switch as the demo starts it.
        var isOn: Bool { self != .off && self != .denied }

        var access: CNAuthorizationStatus {
            switch self {
            case .off: .notDetermined
            case .on, .failed: .authorized
            case .denied: .denied
            case .limited: .limited
            }
        }
    }

    private let access: Mutex<CNAuthorizationStatus>
    private let failsReading: Bool

    init(demo: Demo = .off) {
        access = Mutex(demo.access)
        failsReading = demo == .failed
    }

    func status() -> CNAuthorizationStatus { access.withLock { $0 } }

    func requestAccess() async throws -> Bool {
        access.withLock { access in
            if access == .notDetermined { access = .authorized }
            return ContactsAccess(access).canRead
        }
    }

    func cards(myAddresses: Set<String>) async throws -> [SystemContact] {
        if failsReading { throw CNError(.communicationError) }
        return ContactsAccess(status()).canRead ? SampleData.systemContacts(myAddresses: myAddresses) : []
    }
}
