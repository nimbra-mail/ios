import SwiftUI

/// Threads under TODAY and EARLIER, each row swiping to Done, Snooze and Trash
/// (`ThreadSwipes`), one open at a time.
struct ThreadSections: View {
    let threads: [MailThread]
    @Environment(AppModel.self) private var app
    /// How far in the rows sit from the column's edges: the headers keep to the bar's title.
    @Environment(\.listInset) private var listInset
    /// The row whose swipe buttons show.
    @State private var openRow: String?
    /// The thread a swipe is snoozing, its sheet up.
    @State private var snoozing: MailThread.ID?

    var body: some View {
        let today = threads.filter { Calendar.current.isDateInToday($0.date) }
        let earlier = threads.filter { !Calendar.current.isDateInToday($0.date) }
        LazyVStack(alignment: .leading, spacing: 0) {
            section("TODAY", today)
            section("EARLIER", earlier)
        }
        .padding(.bottom, 24)
        .snoozesThread($snoozing, app: app)
        #if DEBUG
        // `-SwipeDemo leading|trailing|full`: the first row opens its swipe, for screenshots.
        .onAppear {
            if DemoLaunch.string("SwipeDemo") != nil, openRow == nil, let first = (today + earlier).first {
                openRow = ThreadSwipes.key(first.id)
            }
        }
        #endif
    }

    @ViewBuilder
    private func section(_ title: LocalizedStringKey, _ threads: [MailThread]) -> some View {
        if !threads.isEmpty {
            Text(title)
                .nimbraText(.overline)
                .foregroundStyle(Color.textFaint)
                .padding(.horizontal, 20 - listInset)
                .padding(.top, 8)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            ForEach(threads) { thread in
                let id = thread.id
                ThreadLink(id: id) {
                    ThreadRow(thread: thread, pill: accountPill(thread))
                }
                .buttonStyle(.plain)
                // Over the buttons as it slides away from them.
                .background(Color.bgList)
                .swipeRow(
                    id: ThreadSwipes.key(id),
                    openRow: $openRow,
                    leading: [ThreadSwipes.done(id, app: app)],
                    trailing: [
                        ThreadSwipes.snooze { snoozing = id },
                        ThreadSwipes.trash(id, app: app),
                    ],
                    fullSwipeLeading: true,
                    fullSwipeTrailing: true
                )
            }
        }
    }

    /// Merged, each row is tagged with its account, as All inboxes tags them.
    private func accountPill(_ thread: MailThread) -> (name: String, dot: Color)? {
        guard app.isInboxMerged, let account = app.account(thread.id.account) else { return nil }
        return (account.name, account.person.tone.dot)
    }
}
