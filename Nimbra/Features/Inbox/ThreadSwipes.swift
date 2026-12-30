import NimbraCore
import SwiftUI

/// The swipes on a thread's row, as chosen in Settings › Swipe Actions (`Swipes`): Done to
/// the right, Snooze then Trash to the left unless chosen; a full swipe runs the outermost.
/// Done and Trash show the Undo notice, as from the open thread.
enum ThreadSwipes {
    /// The row's key in a list's `openRow`.
    static func key(_ id: MailThread.ID) -> String {
        "\(id.account)\u{1F}\(id.thread)"
    }

    /// A row's buttons each way, and whether a full swipe runs the outermost.
    struct Row {
        var leading: [SwipeAction]
        var trailing: [SwipeAction]
        var fullSwipeLeading: Bool
        var fullSwipeTrailing: Bool
    }

    /// The swipes of `thread`'s row in `mailbox`. `snooze` opens the Snooze sheet and
    /// `deleteForever` asks first, both the list's.
    static func row(
        _ thread: MailThread, in mailbox: Mailbox, swipes: Swipes, app: AppModel,
        snooze: @escaping () -> Void, deleteForever: @escaping () -> Void = {}
    ) -> Row {
        func kinds(_ right: Bool) -> [SwipeButtonKind] {
            swipes.buttons(towardsRight: right, in: mailbox, isUnread: thread.isUnread, isStarred: thread.isStarred)
        }
        let leading = kinds(true)
        let trailing = kinds(false)
        let action = { (kind: SwipeButtonKind) in
            Self.action(kind, id: thread.id, app: app, snooze: snooze, deleteForever: deleteForever)
        }
        return Row(
            leading: leading.map(action),
            trailing: trailing.map(action),
            fullSwipeLeading: Swipes.fullSwipes(leading, towardsRight: true),
            fullSwipeTrailing: Swipes.fullSwipes(trailing, towardsRight: false)
        )
    }

    /// One button: the word under its icon, and its full name for VoiceOver, as the Mac's.
    static func action(
        _ kind: SwipeButtonKind, id: MailThread.ID, app: AppModel,
        snooze: @escaping () -> Void, deleteForever: @escaping () -> Void
    ) -> SwipeAction {
        switch kind {
        case .done:
            SwipeAction(id: "done", icon: .done, title: "Done", accessibilityName: "Mark done", role: .done) {
                Task { await app.markDoneFromThread(id) }
            }
        case .moveToInbox:
            SwipeAction(id: "inbox", icon: .inbox, title: "Inbox", accessibilityName: "Move to inbox", role: .done) {
                Task { await app.moveToInbox(id) }
            }
        case .snooze:
            SwipeAction(id: "snooze", icon: .clock, title: "Snooze", accessibilityName: "Snooze…", role: .snooze, run: snooze)
        case .trash:
            SwipeAction(id: "trash", icon: .trash, title: "Trash", accessibilityName: "Move to trash", role: .destructive) {
                Task { await app.trash(id) }
            }
        case .deleteForever:
            SwipeAction(id: "delete", icon: .trash, title: "Delete", accessibilityName: "Delete forever", role: .destructive, run: deleteForever)
        case .read:
            SwipeAction(id: "read", icon: .mailOpen, title: "Read", accessibilityName: "Mark as read", role: .read) {
                Task { await app.markRead(id) }
            }
        case .unread:
            SwipeAction(id: "read", icon: .mailDot, title: "thread-unread", accessibilityName: "Mark as unread", role: .read) {
                Task { await app.markUnread(id) }
            }
        case .star:
            SwipeAction(id: "star", icon: .star, title: "Star", role: .star) {
                Task { await app.toggleStar(id) }
            }
        case .unstar:
            SwipeAction(id: "star", icon: .starMinus, title: "Unstar", accessibilityName: "Remove star", role: .star) {
                Task { await app.toggleStar(id) }
            }
        }
    }
}

/// The swipes as Settings › Swipe Actions keeps them, for a list (`@AppStorage`, so a change
/// shows at once).
struct SwipeSettings: DynamicProperty {
    @AppStorage(Swipes.Key.right) private var right = Swipes.standard.right
    @AppStorage(Swipes.Key.left) private var left = Swipes.standard.left
    @AppStorage(Swipes.Key.leftFull) private var leftFull = Swipes.standard.leftFull

    var swipes: Swipes {
        Swipes(right: right, left: left, leftFull: leftFull)
    }
}

extension View {
    /// The Snooze sheet for the thread a swipe picked, snoozing it on a choice.
    func snoozesThread(_ thread: Binding<MailThread.ID?>, app: AppModel) -> some View {
        sheet(isPresented: Binding(
            get: { thread.wrappedValue != nil },
            set: { if !$0 { thread.wrappedValue = nil } }
        )) {
            if let id = thread.wrappedValue {
                SnoozeSheet(subject: app.thread(id)?.shownSubject ?? "") { date, onlyIfNoReply in
                    Task { await app.snooze(id, until: date, onlyIfNoReply: onlyIfNoReply) }
                }
            }
        }
    }
}
