import SwiftUI

/// The swipes on a thread's row, as the thread's own bar has them: Done to the right
/// (a full swipe marks it done), Snooze then Trash to the left (a full swipe trashes it).
/// Done and Trash show the Undo notice, as from the open thread.
enum ThreadSwipes {
    /// The row's key in a list's `openRow`.
    static func key(_ id: MailThread.ID) -> String {
        "\(id.account)\u{1F}\(id.thread)"
    }

    static func done(_ id: MailThread.ID, app: AppModel) -> SwipeAction {
        SwipeAction(id: "done", icon: .done, title: "Done", accessibilityName: "Mark done", role: .done) {
            Task { await app.markDoneFromThread(id) }
        }
    }

    static func snooze(_ run: @escaping () -> Void) -> SwipeAction {
        SwipeAction(id: "snooze", icon: .clock, title: "Snooze", accessibilityName: "Snooze…", role: .snooze, run: run)
    }

    static func trash(_ id: MailThread.ID, app: AppModel) -> SwipeAction {
        SwipeAction(id: "trash", icon: .trash, title: "Trash", accessibilityName: "Move to trash", role: .destructive) {
            Task { await app.trash(id) }
        }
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
