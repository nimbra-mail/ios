import Foundation
import NimbraCore

/// What a push's notification says, decided by the Notification Service Extension from
/// what `PushPeek` read: the same words, thread, actions and `acct:` id as the app's own
/// new-mail notification (`MailNotification.newMail`), so a tap opens the thread. Pure, so
/// it is tested without the system.
nonisolated struct PushAlert: Equatable, Sendable {
    var title: String
    var subtitle = ""
    var body: String
    /// Notification Center's group: the account's.
    var threadIdentifier: String?
    /// `thread` (Done, Mark as read) for a thread's notification.
    var category: String?
    /// The `acct:<account>:<thread>` id, for `userInfo[NotificationID.userInfoKey]`.
    var notificationID: String?
    /// Nimbra's mail sound.
    var sound: Bool
    /// Shown without lighting the screen or a sound: a push about mail that should not
    /// notify (without Apple's filtering entitlement, a push cannot be dropped).
    var passive = false

    /// The thread category the app registers (`SystemNotifier`).
    static let threadCategory = "thread"

    /// The new message `news` names, as the app would show it; nothing named (read, gone,
    /// moved, a blocked sender's) is a quiet one.
    static func news(_ news: PushNews, account: PushSnapshot.Account, sound: Bool) -> PushAlert {
        guard let item = news.items.first else { return quiet(account) }
        return PushAlert(
            title: item.sender, subtitle: item.subject, body: item.snippet,
            threadIdentifier: NotificationID.group(account: account.accountID),
            category: threadCategory,
            notificationID: NotificationID.thread(account: account.accountID, thread: item.threadId),
            sound: sound
        )
    }

    /// "New message" from the account: what shows when the message could not be read in
    /// time (offline, the Keychain locked, too slow). Opening it opens the app.
    static func generic(_ account: PushSnapshot.Account?, sound: Bool) -> PushAlert {
        PushAlert(
            title: account?.address ?? String(localized: "Nimbra"),
            body: String(localized: "New message"),
            threadIdentifier: account.map { NotificationID.group(account: $0.accountID) },
            sound: sound
        )
    }

    /// As `generic`, without a sound or lighting the screen: the account's switch or
    /// notifications are off, or the mail should not notify.
    static func quiet(_ account: PushSnapshot.Account?) -> PushAlert {
        var alert = generic(account, sound: false)
        alert.passive = true
        return alert
    }
}
