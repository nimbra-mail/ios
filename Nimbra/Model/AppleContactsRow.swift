import Foundation

/// What the Apple Contacts row in Settings › Contacts offers for what iOS allows: a way to
/// connect until access is asked for, then the switch and how many cards are kept, the
/// picker of cards for limited access, or the way to Settings when access is off there.
nonisolated struct AppleContactsRow: Equatable, Sendable {
    nonisolated enum Control: Equatable, Sendable {
        /// Never asked: "Connect Apple Contacts" asks.
        case connect
        case toggle(isOn: Bool)
        /// Off in iOS Settings: "Open Settings" goes there.
        case openSettings
        /// Not the person's to change (Screen Time, a device profile).
        case unavailable
    }

    nonisolated enum Status: Equatable, Sendable {
        /// How many cards the engine keeps.
        case contacts(Int)
        /// The first read is under way.
        case syncing
        case offInSettings
        case notAllowed
    }

    let control: Control
    let status: Status?
    /// Limited access, switched on: "Choose contacts" opens the picker.
    let choosesContacts: Bool

    init(access: ContactsAccess, isOn: Bool, kept: Int?, isSyncing: Bool) {
        switch access {
        case .notDetermined:
            self.init(control: .connect, status: nil)
        case .authorized, .limited:
            let status: Status? = if !isOn {
                nil
            } else if let kept, !(isSyncing && kept == 0) {
                .contacts(kept)
            } else if isSyncing {
                .syncing
            } else {
                nil
            }
            self.init(control: .toggle(isOn: isOn), status: status, choosesContacts: access == .limited && isOn)
        case .denied:
            self.init(control: .openSettings, status: .offInSettings)
        case .restricted:
            self.init(control: .unavailable, status: .notAllowed)
        }
    }

    private init(control: Control, status: Status?, choosesContacts: Bool = false) {
        self.control = control
        self.status = status
        self.choosesContacts = choosesContacts
    }
}
