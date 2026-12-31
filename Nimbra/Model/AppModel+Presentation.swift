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
        get { alert != nil && addingAccount == nil && !showsSettings && !showsSignInSheet }
        set { if !newValue { alert = nil } }
    }

    /// The toast Settings shows over its pages: only what its filters say. Any other (Undo
    /// send) stays in the window, where its action can open what it needs to.
    var settingsToast: Toast? { showsSettings && toast?.isAboutFilters == true ? toast : nil }

    /// The toasts the window shows, from the top, two at most: the one up, unless Settings has
    /// it, over the latest message still in its undo time.
    var windowToasts: [Toast] {
        [settingsToast == nil ? toast : nil, heldSendToasts.last].compactMap(\.self)
    }

    /// What the Undo key runs: the newest toast's Undo, or the held message's under it. Never Open.
    var newestToastAction: Toast.Action? {
        if let action = toast?.action, action.isUndo { return action }
        return heldSendToasts.last?.action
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
