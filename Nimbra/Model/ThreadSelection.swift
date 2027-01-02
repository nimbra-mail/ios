import Foundation
import NimbraCore

/// Threads picked in one list to act on together (`AppModel+Selection`): the list, what is
/// picked, and where a Shift-click extends from.
nonisolated struct ThreadSelection: Equatable, Sendable {
    /// The list being selected in: picking elsewhere starts again.
    let key: ListingKey
    var ids: Set<MailThread.ID> = []
    /// The last row picked or unpicked, where Shift extends from.
    var anchor: MailThread.ID?
    /// Picking inside an open group: whose.
    var sender: String?
    /// Picking in Mailboxes' own list, which has every thread: no Starred section there.
    var isFlat = false
}

/// What an action on many conversations does (`AppModel+BulkActions`): one change, sent a
/// batch at a time, with one inverse for its Undo.
nonisolated enum BulkAction: Equatable, Sendable {
    /// Read, unread, star, unstar, Done, Trash, Spam.
    case apply(ThreadAction)
    /// Back to the inbox from Done, Spam or Trash (`Mailbox.restoringAction`): out of that list.
    case restore(ThreadAction, from: Mailbox)
    case label(MailLabel)
    case unlabel(MailLabel)
    /// Move to: the label on, then (from an inbox) out of the inbox, as on the Mac.
    case move(MailLabel, leavesInbox: Bool)
    /// Move to's Undo: back in the inbox, then the label off.
    case unmove(MailLabel, leavesInbox: Bool)
    case snooze(until: Date, onlyIfNoReply: Bool)
    /// Snooze's Undo.
    case unsnooze

    /// What reverses it, for Undo; nil when nothing does.
    var inverse: BulkAction? {
        switch self {
        // Read and star reverse each other; the engine knows the rest (Done's is Move to inbox).
        case .apply(.markRead): .apply(.markUnread)
        case .apply(.markUnread): .apply(.markRead)
        case .apply(.star): .apply(.unstar)
        case .apply(.unstar): .apply(.star)
        case .apply(let action), .restore(let action, _): undoAction(action: action).map(BulkAction.apply)
        case .label(let label): .unlabel(label)
        case .unlabel(let label): .label(label)
        case .move(let label, let leaves): .unmove(label, leavesInbox: leaves)
        case .unmove(let label, let leaves): .move(label, leavesInbox: leaves)
        case .snooze: .unsnooze
        case .unsnooze: nil
        }
    }

    /// The rows leave the lists they are in at once (Done, Trash, Spam, a snooze).
    var removesEverywhere: Bool {
        switch self {
        case .apply(let action): [.done, .trash, .spam].contains(action)
        case .snooze: true
        default: false
        }
    }

    /// The glyph of the toast that says it.
    var icon: NimbraIcon {
        switch self {
        case .apply(.markRead): .mailOpen
        case .apply(.markUnread): .mailDot
        case .apply(.star): .star
        case .apply(.unstar): .starMinus
        case .apply(.trash): .trash
        case .apply(.spam): .ban
        case .restore, .apply(.moveToInbox), .apply(.untrash), .apply(.notSpam): .inbox
        case .label, .unlabel: .tag
        case .move, .unmove: .folder
        case .snooze(_, let onlyIfNoReply): onlyIfNoReply ? .bell : .clock
        case .unsnooze: .inbox
        case .apply: .done
        }
    }
}

/// What can be done to the threads picked in a mailbox, as the Mac's bar for a selection
/// offers it (desktop's `bulk_pane`) and as each single action's rules are.
nonisolated struct BulkOptions: Equatable, Sendable {
    /// Done in an inbox; the way back to the inbox in Done, Spam and Trash; nil elsewhere.
    var primary: BulkAction?
    /// Mark as read while any is unread, else mark as unread.
    var read: ThreadAction
    /// Star while any is not starred, else remove the star.
    var star: ThreadAction
    /// The one account they all belong to: labels are an account's own, so Label and Move
    /// to need one.
    var account: Account.ID?
    /// Label (where labels are not folders: there it would only move them, as Move to does).
    var canLabel: Bool
    /// Snooze, in an inbox only.
    var canSnooze: Bool
    var canReportSpam: Bool
    /// In Trash, Delete forever takes Trash's place.
    var deletesForever: Bool

    /// `hasLabels`: whether an account keeps labels (Gmail) rather than folders; nil for an
    /// account not known.
    init(mailbox: Mailbox, threads: [MailThread], hasLabels: (Account.ID) -> Bool?) {
        if mailbox.isInboxLike {
            primary = .apply(.done)
        } else if let restoring = mailbox.restoringAction {
            primary = .restore(restoring, from: mailbox)
        } else {
            primary = nil
        }
        read = threads.contains(where: \.isUnread) ? .markRead : .markUnread
        star = threads.allSatisfy(\.isStarred) && !threads.isEmpty ? .unstar : .star
        let accounts = Set(threads.map(\.id.account))
        account = accounts.count == 1 ? accounts.first : nil
        canLabel = account.flatMap(hasLabels) ?? false
        canSnooze = mailbox.isInboxLike
        canReportSpam = mailbox != .spam && mailbox != .trash
        deletesForever = mailbox == .trash
    }
}

/// A thread an action on many conversations takes in, as it was before: to put it back
/// where it was listed when it fails, is cancelled or is undone.
nonisolated struct BulkItem: Sendable {
    let thread: MailThread
    /// The listings it was in, and where.
    let places: [ListingKey: Int]
    /// The open groups that found it beyond their list.
    var found: [SenderGroupRef] = []

    var id: MailThread.ID { thread.id }
}

/// How an action on many conversations went.
nonisolated struct BulkResult: Sendable {
    let action: BulkAction
    /// Made, or waiting on the device for the connection (offline).
    let went: [BulkItem]
    /// Refused, each with why; put back.
    let failed: [(item: BulkItem, reason: String)]
    /// Stopped by Cancel before they went out; put back, nothing sent for them.
    let stopped: [BulkItem]
}
