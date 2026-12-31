import NimbraCore
import SwiftUI

/// A mail Search found: it opens its thread and swipes as the lists' rows do, as chosen in
/// Settings, for the mailbox it is in.
struct SearchResultRow: View {
    @Environment(AppModel.self) private var app
    let thread: MailThread
    @Binding var openRow: String?
    @Binding var snoozing: MailThread.ID?
    @Binding var deleting: MailThread.ID?
    /// Not private: a private stored property would make the memberwise init private on
    /// older Swift compilers (Xcode 26), which callers need.
    var swipeSettings = SwipeSettings()

    var body: some View {
        let id = thread.id
        // Mail in the inbox says so: with no label at all, it is archived.
        let place = thread.place ?? (app.isListedInInbox(id) ? .inbox : .done)
        let swipes = ThreadSwipes.row(
            thread, in: place, swipes: swipeSettings.swipes, app: app,
            snooze: { snoozing = id }, deleteForever: { deleting = id }
        )
        NavigationLink(value: id) {
            ThreadRow(thread: thread, showsPlace: true)
                .environment(\.listsEveryAccount, app.searchedAccounts.count > 1)
        }
        .buttonStyle(.plain)
        .background(Color.bgList)
        .swipeRow(
            id: ThreadSwipes.key(id), openRow: $openRow,
            leading: swipes.leading, trailing: swipes.trailing,
            fullSwipeLeading: swipes.fullSwipeLeading, fullSwipeTrailing: swipes.fullSwipeTrailing
        )
    }
}
