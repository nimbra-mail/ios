import Foundation

/// Where adding an account starts: the providers (09 · Add account), another address
/// straight away (10 · IMAP setup, from Welcome), or Gmail with an app password (Welcome's
/// Google button while Google's sign-in is closed to new accounts).
nonisolated enum AddAccountStart: Identifiable, Hashable, Sendable {
    case providers, otherAddress, gmail

    var id: Self { self }
}

/// What the root view presents for the model: the add-account sheet and alerts.
extension AppModel {
    /// The alert, while it is up. Dismissing it clears it.
    var showsAlert: Bool {
        get { alert != nil }
        set { if !newValue { alert = nil } }
    }

    /// The alert, shown by the root view when no sheet covers it (the sheet shows its own).
    var showsRootAlert: Bool {
        get { alert != nil && addingAccount == nil && !showsSettings && !setsUpFromComputer }
        set { if !newValue { alert = nil } }
    }

    /// The alert, shown by Settings when setting up from a computer does not cover it.
    var showsSettingsAlert: Bool {
        get { alert != nil && !setsUpFromComputer }
        set { if !newValue { alert = nil } }
    }

    /// Set up from my computer, over Welcome (or the app behind it, once accounts came).
    var setsUpOverRoot: Bool {
        get { setsUpFromComputer && !showsSettings }
        set { if !newValue { setsUpFromComputer = false } }
    }

    /// Set up from my computer, over Settings.
    var setsUpOverSettings: Bool {
        get { setsUpFromComputer && showsSettings }
        set { if !newValue { setsUpFromComputer = false } }
    }
}

extension MailError {
    /// The alert's title.
    var title: String {
        switch self {
        case .signedOut, .needsAppPassword: String(localized: "Signed out")
        case .notConfigured: String(localized: "Sign-in isn’t set up")
        case .offline: String(localized: "You’re offline")
        default: String(localized: "That didn’t work")
        }
    }
}
