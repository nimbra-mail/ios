import NimbraCore
import SwiftUI

/// A thread in a mailbox's list: the kit's Thread Row as that mailbox shows it, opening the
/// thread (a draft opens in the composer), with the Mac's row actions in its context menu.
/// It swipes as the Inbox's rows do (`ThreadSwipes`) where those apply: Done and Snooze in an
/// inbox, Trash everywhere, and in Trash, Delete forever (asked first, by the list).
struct MailboxThreadLink: View {
    let thread: MailThread
    let mailbox: Mailbox
    /// The Labels sheet, presented by the list.
    @Binding var labelling: LabelRequest?
    /// Delete forever, asked first by the list (`deletesForever`).
    @Binding var deleting: MailThread.ID?
    /// The list's row whose swipe buttons show.
    @Binding var openRow: String?
    /// The thread a swipe is snoozing, its sheet up (the list's).
    @Binding var snoozing: MailThread.ID?
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        Group {
            if mailbox == .drafts {
                // A draft opens in the composer (Compose's `openDraft`).
                Button { Task { await app.openDraft(thread: thread.id) } } label: { row }
            } else {
                ThreadLink(id: thread.id) { row }
            }
        }
        .buttonStyle(.plain)
        .contextMenu { menu }
        // Over the buttons as it slides away from them.
        .background(Color.bgList)
        .swipeRow(
            id: ThreadSwipes.key(thread.id),
            openRow: $openRow,
            leading: mailbox.isInboxLike ? [ThreadSwipes.done(thread.id, app: app)] : [],
            trailing: trailingSwipes,
            fullSwipeLeading: true,
            // Delete forever asks first: never on a full swipe.
            fullSwipeTrailing: mailbox != .trash
        )
    }

    private var trailingSwipes: [SwipeAction] {
        let id = thread.id
        if mailbox == .trash {
            return [SwipeAction(id: "delete", icon: .trash, title: "Delete", accessibilityName: "Delete forever", role: .destructive) {
                deleting = id
            }]
        }
        let trash = ThreadSwipes.trash(id, app: app)
        return mailbox.isInboxLike ? [ThreadSwipes.snooze { snoozing = id }, trash] : [trash]
    }

    private var row: some View {
        ThreadRow(
            thread: thread,
            pill: pill,
            ownLabel: ownLabel,
            time: wakeTime,
            placeholder: app.account(thread.id.account)?.person,
            inDrafts: mailbox == .drafts,
            ownCopies: mailbox == .drafts || mailbox == .sent
        )
    }

    /// Drafts marks each row a draft. Rows are not tagged with their account, in a merged
    /// list either: the Mac does not, and a domain cannot tell two Gmail accounts apart.
    private var pill: (name: String, dot: Color)? {
        if mailbox == .drafts { return (String(localized: "Draft"), .accentRose) }
        return nil
    }

    /// The label this list is, by name: in All inboxes, each account's label by that name.
    private var ownLabel: String? {
        guard case .label(let id) = mailbox else { return nil }
        return app.labelNames(thread.id.account)[id]
            ?? app.accounts.lazy.compactMap { app.labelNames($0.id)[id] }.first
    }

    /// When a snoozed thread or reminder comes back: "Fri 8:00 AM".
    private var wakeTime: String? {
        guard mailbox == .snoozed || mailbox == .reminders, let date = app.wakeTime(thread.id) else { return nil }
        return Calendar.current.isDateInToday(date)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    @ViewBuilder
    private var menu: some View {
        let id = thread.id
        Button(thread.isUnread ? "Mark as read" : "Mark as unread") {
            Task { thread.isUnread ? await app.markRead(id) : await app.markUnread(id) }
        }
        Button(thread.isStarred ? "Remove star" : "Star") {
            Task { await app.toggleStar(id) }
        }
        if mailbox.isInboxLike {
            Button("Mark done") { Task { await app.markDone(id) } }
        } else if mailbox.restoringAction != nil {
            Button("Move to inbox") { Task { await app.moveToInbox(id) } }
        }
        // Where a label is a folder (IMAP, Microsoft), labelling moves the thread: Move to does it.
        if app.account(id.account)?.kind.hasLabels != false {
            Button("Label…") { labelling = LabelRequest(thread: id, mode: .label) }
        }
        Button("Move to…") { labelling = LabelRequest(thread: id, mode: .move) }
        Divider()
        if mailbox == .trash {
            Button("Delete forever", role: .destructive) { deleting = id }
        } else {
            Button("Move to trash", role: .destructive) { Task { await app.trash(id) } }
        }
        if mailbox != .spam, mailbox != .trash {
            Button("Report spam", role: .destructive) { Task { await app.reportSpam(id) } }
        }
        if let gmail = app.gmailURL(for: id) {
            Divider()
            Button("Open in Gmail") { openURL(gmail) }
        }
    }
}
