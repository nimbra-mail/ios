import NimbraCore
import SwiftUI

/// A thread in a mailbox's list: the kit's Thread Row as that mailbox shows it, opening the
/// thread (a draft opens in the composer), with the Mac's row actions in its context menu
/// (`ThreadRowMenu`).
/// It swipes as the Inbox's rows do (`ThreadSwipes`, as chosen in Settings) where those
/// apply: Done and Snooze in an inbox, Done as Move to inbox in Done, Spam and Trash, and in
/// Trash, Trash as Delete forever (asked first, by the list).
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
    /// Not private: a private stored property would make the memberwise init private on
    /// older Swift compilers (Xcode 26), which callers need.
    var swipeSettings = SwipeSettings()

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
        .contextMenu { ThreadRowMenu(thread: thread, mailbox: mailbox, labelling: $labelling, deleting: $deleting) }
        // Over the buttons as it slides away from them.
        .background(Color.bgList)
        .swipeRow(
            id: ThreadSwipes.key(thread.id),
            openRow: $openRow,
            leading: swipes.leading,
            trailing: swipes.trailing,
            fullSwipeLeading: swipes.fullSwipeLeading,
            // Delete forever asks first: never on a full swipe.
            fullSwipeTrailing: swipes.fullSwipeTrailing
        )
    }

    /// The swipes chosen in Settings, as this mailbox has them.
    private var swipes: ThreadSwipes.Row {
        let id = thread.id
        return ThreadSwipes.row(
            thread, in: mailbox, swipes: swipeSettings.swipes, app: app,
            snooze: { snoozing = id }, deleteForever: { deleting = id }
        )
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
}
