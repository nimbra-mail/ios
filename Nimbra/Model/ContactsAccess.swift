import Contacts

/// What iOS lets Nimbra do with Apple Contacts, as Settings › Privacy › Contacts has it.
nonisolated enum ContactsAccess: Equatable, Sendable {
    /// Never asked: only something the person does asks (never the launch).
    case notDetermined
    case authorized
    /// The cards the person picked (`ContactAccessButton`, `contactAccessPicker`).
    case limited
    case denied
    /// Not the person's to give (Screen Time, a device profile).
    case restricted

    init(_ status: CNAuthorizationStatus) {
        self = switch status {
        case .notDetermined: .notDetermined
        case .authorized: .authorized
        case .limited: .limited
        case .denied: .denied
        case .restricted: .restricted
        @unknown default: .denied
        }
    }

    /// The cards can be read: all of them, or the ones picked.
    var canRead: Bool {
        self == .authorized || self == .limited
    }
}
