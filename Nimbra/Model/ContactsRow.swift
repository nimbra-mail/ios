import Foundation
import NimbraCore

/// What an account's row in Settings › Contacts offers for where its contacts stand: a
/// way to connect them until they are, then the switch and its status.
nonisolated struct ContactsRow: Equatable, Sendable {
    nonisolated enum Control: Equatable, Sendable {
        /// Not connected yet: "Connect `service` Contacts" (nil: "Connect Contacts"). A
        /// sign-in on the provider's page, or a field for an app password.
        case connect(service: String?, withPassword: Bool)
        /// Connected: the switch.
        case toggle(isOn: Bool, isEnabled: Bool)
    }

    let control: Control
    let status: ContactsStatusLine?
    /// The last sync failed: Retry syncs now.
    let canRetry: Bool

    init(_ status: ContactsStatus, email: String) {
        let service = status.provider.serviceName(email: email)
        switch status.state {
        case .off:
            self.init(control: .toggle(isOn: false, isEnabled: true), status: nil)
        case .waiting:
            self.init(control: .toggle(isOn: true, isEnabled: true), status: nil)
        case .synced:
            self.init(control: .toggle(isOn: true, isEnabled: true), status: .contacts(status.contacts))
        case .syncing(let done):
            self.init(control: .toggle(isOn: true, isEnabled: true), status: .syncing(done: done))
        case .needsPermission:
            // A CardDAV server has no sign-in page: its contacts connect with a password.
            self.init(control: .connect(service: service, withPassword: status.provider.signInProvider == nil), status: nil)
        case .needsAppPassword:
            self.init(control: .connect(service: service, withPassword: true), status: nil)
        case .notAvailable:
            self.init(control: .toggle(isOn: false, isEnabled: false), status: .notAvailable)
        case .failed(let message, _):
            self.init(control: .toggle(isOn: true, isEnabled: true), status: .failed(message), canRetry: true)
        case .rateLimited(let untilMs):
            self.init(control: .toggle(isOn: true, isEnabled: true), status: .syncsAgain(Date(timeIntervalSince1970: Double(untilMs) / 1000)))
        case .signedOut:
            self.init(control: .toggle(isOn: status.enabled, isEnabled: true), status: .notSignedIn)
        }
    }

    private init(control: Control, status: ContactsStatusLine?, canRetry: Bool = false) {
        self.control = control
        self.status = status
        self.canRetry = canRetry
    }
}
