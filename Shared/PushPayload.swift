import Foundation

/// What Nimbra's push server sends in a push's `n` (the push contract): what it is about
/// and which account, by its opaque `hint` (never an address).
nonisolated struct PushPayload: Equatable, Sendable {
    nonisolated enum Kind: Equatable, Sendable {
        /// Microsoft: a new message in the inbox, by its Graph id (an alert the extension
        /// fills in).
        case graphMessage(id: String)
        /// Gmail: the inbox changed (a silent push: the app checks for new mail).
        case gmailChange(historyID: String?)
        /// The server asks the app to renew the account's push (a silent push).
        case renew
        /// Microsoft, every folder: something changed in the whole mailbox (a silent push,
        /// coalesced: the relay cannot tell the folder). The app checks for changes and
        /// notifies only what is new outside the inbox; the inbox's came as alerts.
        case folderChange
    }

    let kind: Kind
    let hint: String

    /// Nil for a push that is not Nimbra's, or of a version this app does not know.
    init?(userInfo: [AnyHashable: Any]) {
        guard let n = userInfo["n"] as? [String: Any],
              (n["v"] as? Int) == 1,
              let hint = n["a"] as? String, !hint.isEmpty,
              let p = n["p"] as? String else { return nil }
        switch p {
        case "m":
            guard let id = n["m"] as? String, !id.isEmpty else { return nil }
            kind = .graphMessage(id: id)
        case "g":
            kind = .gmailChange(historyID: n["h"] as? String)
        case "r":
            kind = .renew
        case "f":
            kind = .folderChange
        default:
            return nil
        }
        self.hint = hint
    }
}
