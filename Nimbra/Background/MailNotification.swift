import Foundation
import NimbraCore

/// A local notification as Nimbra shows it, before it becomes a `UNNotificationRequest`:
/// what it says and when, decided here so the rules are tested without the system.
///
/// Ids follow the Mac's (`notify.rs`): `acct:<account>:<thread>`, and `acct:<account>:more`
/// for the summary of the rest. A thread therefore never stacks up twice, and a snooze's
/// return replaces the new-mail notification of the same thread.
nonisolated struct MailNotification: Equatable, Sendable {
    let id: String
    let account: Account.ID
    /// The thread it opens; nil for the summary.
    let thread: String?
    let title: String
    var subtitle = ""
    var body: String
    /// Plays Nimbra's mail sound (Preferences).
    let sound: Bool
    /// The notification sound file or option chosen in Settings.
    var soundName: String?
    /// When it shows: now when nil (new mail), else the snooze's return.
    var fireDate: Date?
    /// Who wrote the new mail it is about, for their picture beside it; nil for the summary
    /// and a snooze's return.
    var sender: From?
    /// The sender's picture (`SenderIntent.picture`), once found: then iOS shows it beside
    /// the notification (`SenderIntent`).
    var picture: Data?
    /// New mail filed in the user's own folders and labels, not the inbox
    /// (`newUnreadElsewhere`): it goes once read, trashed, spammed or deleted, never for
    /// not being in the inbox (`AppModel.withdrawReadNotifications`).
    var elsewhere = false

    /// The sender of a thread's new mail: their name and address, and how far the mail was
    /// vouched for, which decides what picture may stand for them.
    struct From: Equatable, Sendable {
        let name: String
        let address: String
        let authenticity: Authenticity
    }

    /// A thread's notification has Done and Mark as read; the summary has none.
    var hasActions: Bool { thread != nil }
    /// Grouped by account in Notification Center, as on the Mac.
    var group: String { NotificationID.group(account: account) }

    static func id(account: Account.ID, thread: String) -> String { NotificationID.thread(account: account, thread: thread) }

    /// The account and thread an id is about; the thread is nil for the summary.
    static func parse(_ id: String) -> (account: Account.ID, thread: String?)? {
        NotificationID.parse(id)
    }

    /// A Send later message that was due and cannot be protected as it asks. It names neither
    /// its subject nor who it is to: either may be what was to be encrypted.
    static func heldSend(account: Account.ID, draft: String, sound: Bool, soundName: String? = nil) -> MailNotification {
        MailNotification(
            id: NotificationID.heldSend(account: account, draft: draft), account: account, thread: nil,
            title: String(localized: "A scheduled message was not sent"),
            body: String(localized: "Open Nimbra to see why."),
            sound: sound, soundName: soundName
        )
    }

    // MARK: Encrypted mail

    /// What the device knows of a thread before its words go on the lock screen.
    enum Reading: Sendable {
        /// None of its messages came encrypted.
        case clear
        /// One did: what the store has of it may be decrypted.
        case sealed
        /// It is not kept here, or could not be read.
        case unknown

        init(_ kept: NimbraCore.MailThread?) {
            self = switch kept {
            case nil: .unknown
            case .some(let thread): thread.isSealed ? .sealed : .clear
            }
        }
    }

    /// The notification without the thread's subject and words, unless it is known to have
    /// come in the clear: they may be decrypted ones. Who wrote it stays, which is never
    /// encrypted.
    func withholding(_ reading: Reading, from sender: String = "") -> MailNotification {
        guard reading != .clear, thread != nil else { return self }
        var note = self
        note.subtitle = ""
        note.body = switch reading {
        case .sealed: String(localized: "Encrypted message")
        default: sender.isEmpty ? String(localized: "New message") : sender
        }
        return note
    }

    // MARK: Rules

    /// New mail from `check_for_changes`, as the Mac shows it: nothing when notifications
    /// are off (`notify`) or the account's switch is off; one notification for each thread
    /// the engine names (the first few, blocked senders already left out), then one that
    /// counts the rest. Sender, subject and the snippet, as the lock screen in Figma shows.
    static func newMail(_ result: SyncResult, account: Account.ID, muted: Bool, sound: Bool, soundName: String? = nil) -> [MailNotification] {
        guard result.notify, !muted else { return [] }
        let filed = Set(result.newUnreadElsewhere)
        var notes = result.named.map { row in
            var note = thread(row, account: account, sound: sound, soundName: soundName)
            note.elsewhere = filed.contains(row.id)
            return note
        }
        if result.moreNew > 0 {
            notes.append(MailNotification(
                id: NotificationID.summary(account: account), account: account, thread: nil,
                title: String(localized: "Nimbra"),
                body: String(AttributedString(localized: "^[\(Int(result.moreNew)) more new message](inflect: true)").characters),
                sound: sound, soundName: soundName
            ))
        }
        return notes
    }

    /// A check's new mail split by where it came: the inbox's, and the mail filed in the
    /// user's own folders and labels (`newUnreadElsewhere`, only while Preferences notify
    /// about all folders) as a result of its own, named and counted as `newMail` shows it.
    /// The engine names and counts both together; the elsewhere part keeps its named
    /// threads and counts the rest of its own.
    static func split(_ result: SyncResult) -> (inbox: [NimbraCore.ThreadRow], elsewhere: SyncResult) {
        let filed = Set(result.newUnreadElsewhere)
        let named = result.named.filter { filed.contains($0.id) }
        var elsewhere = result
        elsewhere.named = named
        elsewhere.moreNew = UInt32(max(filed.count - named.count, 0))
        return (result.named.filter { !filed.contains($0.id) }, elsewhere)
    }

    /// One new thread: sender, subject and the snippet, as the lock screen in Figma shows.
    static func thread(_ row: NimbraCore.ThreadRow, account: Account.ID, sound: Bool, soundName: String? = nil) -> MailNotification {
        let owner = row.accountId ?? account
        return MailNotification(
            id: id(account: owner, thread: row.id), account: owner, thread: row.id,
            title: row.sender, subtitle: row.subject, body: row.snippet, sound: sound, soundName: soundName,
            sender: from(row)
        )
    }

    /// Who a row's new mail is from; nil when the row names no address.
    static func from(_ row: NimbraCore.ThreadRow) -> From? {
        let address = (row.senderAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@") else { return nil }
        return From(name: row.sender, address: address, authenticity: row.authenticity)
    }

    /// A snooze or a reminder coming back: "Back from snooze", or "No reply yet" for a
    /// reminder, over the subject (the Mac's words). `at` schedules it for its time.
    static func snoozeReturn(_ snoozed: SnoozedThread, account: Account.ID, sound: Bool, soundName: String? = nil, at fireDate: Date? = nil) -> MailNotification {
        let owner = snoozed.accountId ?? account
        return MailNotification(
            id: id(account: owner, thread: snoozed.threadId), account: owner, thread: snoozed.threadId,
            title: snoozed.onlyIfNoReply ? String(localized: "No reply yet") : String(localized: "Back from snooze"),
            body: snoozed.subject, sound: sound, soundName: soundName, fireDate: fireDate
        )
    }

    /// The snoozes' returns to schedule now: those still ahead, of accounts whose switch is
    /// on, the soonest first and at most `limit` of them (iOS keeps 64 waiting).
    static func returns(
        _ snoozed: [(account: Account.ID, thread: SnoozedThread)], now: Date, muted: Set<Account.ID>, sound: Bool, soundName: String? = nil, limit: Int = 64
    ) -> [MailNotification] {
        snoozed
            .filter { Date(milliseconds: $0.thread.untilMs) > now && !muted.contains($0.thread.accountId ?? $0.account) }
            .sorted { $0.thread.untilMs < $1.thread.untilMs }
            .prefix(limit)
            .map { snoozeReturn($0.thread, account: $0.account, sound: sound, soundName: soundName, at: Date(milliseconds: $0.thread.untilMs)) }
    }
}
