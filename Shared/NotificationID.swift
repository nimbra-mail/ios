import Foundation

/// Notification ids as the Mac writes them (`notify.rs`): `acct:<account>:<thread>`, and
/// `acct:<account>:more` for the summary of the rest. The app posts its own notifications
/// under these ids; a push's notification keeps the id APNs gave it, so its id goes in
/// `userInfo[NotificationID.userInfoKey]` (the extension puts it there).
nonisolated enum NotificationID {
    /// Where a push's notification carries its `acct:` id.
    static let userInfoKey = "nimbra.id"
    /// Set (true) on the app's notification of new mail filed in the user's own folders and
    /// labels (Notify about: All folders): it is not in the inbox, so it goes only once read,
    /// trashed, spammed or deleted.
    static let elsewhereKey = "nimbra.elsewhere"
    static let summaryThread = "more"

    static func thread(account: String, thread: String) -> String { "acct:\(account):\(thread)" }
    static func summary(account: String) -> String { "acct:\(account):\(summaryThread)" }
    /// A Send later message that could not go (`AppModel+HeldSends`); no thread's, so nothing a
    /// thread's notification does touches it.
    static func heldSend(account: String, draft: String) -> String { "send:\(account):\(draft)" }
    /// The account a `heldSend` id is of; nil for any other text.
    static func heldSendAccount(_ id: String) -> String? {
        guard id.hasPrefix("send:") else { return nil }
        let parts = id.dropFirst(5).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return String(parts[0])
    }
    /// Notification Center groups an account's notifications under this.
    static func group(account: String) -> String { "acct:\(account)" }

    /// The account and thread an id is about; the thread is nil for the summary.
    static func parse(_ id: String) -> (account: String, thread: String?)? {
        guard id.hasPrefix("acct:") else { return nil }
        let rest = id.dropFirst(5)
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let account = String(rest[..<colon])
        let thread = String(rest[rest.index(after: colon)...])
        guard !account.isEmpty, !thread.isEmpty else { return nil }
        return (account, thread == summaryThread ? nil : thread)
    }

    /// The `acct:` id a delivered notification is about: the one the extension put in its
    /// `userInfo` (a push), else its request's own identifier (the app's).
    static func of(identifier: String, userInfo: [AnyHashable: Any]) -> String {
        if let id = userInfo[userInfoKey] as? String, parse(id) != nil { return id }
        return identifier
    }
}
