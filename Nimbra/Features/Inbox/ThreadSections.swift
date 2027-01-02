import SwiftUI

/// Threads under TODAY, YESTERDAY and so on (with Starred first, the starred ones under STARRED above
/// them, under EVERYTHING ELSE), each row swiping as chosen in Settings (`ThreadSwipes`), one
/// open at a time, with the Mac's row menu on a long press (`ThreadRowMenu`).
struct ThreadSections: View {
    let threads: [MailThread]
    /// The list whose next page comes in once its last row is reached.
    var more: ListingKey?
    @Environment(AppModel.self) private var app
    /// How far in the rows sit from the column's edges: the headers keep to the bar's title.
    @Environment(\.listInset) private var listInset
    @Environment(\.pushesMailboxPages) private var pushesMailboxPages
    @Environment(\.selectThread) private var selectThread
    /// The row whose swipe buttons show.
    @State private var openRow: String?
    /// The thread a swipe is snoozing, its sheet up.
    @State private var snoozing: MailThread.ID?
    /// The Labels sheet, from a row's menu.
    @State private var labelling: LabelRequest?
    /// Never set: the inbox has no Delete forever (only Trash does).
    @State private var deleting: MailThread.ID?
    /// Whose sender "Always show in…" is about.
    @State private var sorting: MailThread.ID?
    @AppStorage(InboxType.key) private var inboxType = InboxType.standard
    /// Not private: a private stored property would make the memberwise init private on
    /// older Swift compilers (Xcode 26), which callers need.
    var swipeSettings = SwipeSettings()
    /// The thread beside the list, which stays in the Starred section.
    @Environment(\.selectedThread) private var selectedThread
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        // A group stands at its newest conversation.
        let entries = app.inboxKey.map { app.entries(in: $0, threads: threads) } ?? threads.map(ListEntry.thread)
        let groups = Dictionary(entries.compactMap { entry in
            if case .group = entry { (entry.id, entry) } else { nil }
        }, uniquingKeysWith: { first, _ in first })
        let layout = app.inboxLayout(
            entries.map(\.thread), starredFirst: inboxType == .starredFirst,
            keeping: Set([selectedThread.flatMap(\.self)].compactMap(\.self))
        )
        LazyVStack(alignment: .leading, spacing: 0) {
            if let starred = layout.starred {
                if layout.isStarredMarked {
                    VStack(alignment: .leading, spacing: 0) {
                        heading(Text("STARRED"))
                        rows(starred, groups: groups, ground: starredGround)
                        if layout.hasMoreStarred { showAll }
                    }
                    // Rounded where the column insets the rows.
                    .background(starredGround, in: .rect(cornerRadius: listInset > 0 ? 12 : 0))
                } else {
                    heading(Text("STARRED"))
                    rows(starred, groups: groups)
                }
                if !layout.groups.isEmpty { heading(Text("EVERYTHING ELSE")) }
            }
            ForEach(layout.groups) { group in
                heading(Text(verbatim: group.title))
                rows(group.threads, groups: groups)
            }
            // In the lazy stack itself: in a plain one it would be on screen from the start.
            if let more, app.listings[more]?.nextPage != nil {
                ListEnd(key: more, rows: entries.count) { await app.loadMoreListing(more) }
                    .padding(.vertical, 16)
            }
        }
        .padding(.bottom, 24)
        // All inboxes: each row names its account.
        .environment(\.listsEveryAccount, app.inboxKey?.isEveryAccount == true)
        .snoozesThread($snoozing, app: app)
        .sheet(item: $labelling) { LabelsSheet(request: $0) }
        .sortsSender($sorting)
        // Select all takes it too.
        .onChange(of: selectedThread.flatMap(\.self), initial: true) { _, open in app.openInList = open }
        #if DEBUG
        // `-SwipeDemo leading|trailing|full`: the first row opens its swipe, for screenshots.
        .onAppear {
            let layout = ThreadGroup.inbox(threads, starredFirst: inboxType == .starredFirst)
            let first = (layout.starred ?? []).first ?? layout.groups.first?.threads.first
            if DemoLaunch.string("SwipeDemo") != nil, openRow == nil, let first {
                openRow = ThreadSwipes.key(first.id)
            }
        }
        #endif
    }

    private func heading(_ title: Text) -> some View {
        title
            .nimbraText(.overline)
            .foregroundStyle(Color.textFaint)
            .padding(.horizontal, 20 - listInset)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }

    /// The soft amber behind the Starred section, as the Mac's.
    private var starredGround: Color {
        Color.bgList.mix(with: .accentAmber, by: colorScheme == .dark ? 0.09 : 0.06)
    }

    private var showAll: some View {
        Button { app.showAllStarred() } label: {
            Text("Show all")
                .nimbraText(.footnote)
                .foregroundStyle(Color.accent)
                .padding(.horizontal, 20 - listInset)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func rows(_ threads: [MailThread], groups: [MailThread.ID: ListEntry], ground: Color = .bgList) -> some View {
        let key = app.inboxKey
        let selecting = app.isSelecting(in: key)
        return ForEach(threads) { thread in
            if let key, case .group(let sender, let grouped) = groups[thread.id] {
                SenderGroupLink(key: key, sender: sender, threads: grouped, pushesPage: pushesMailboxPages)
                    .background(ground)
                    .id(thread.id)
            } else {
                row(thread, key: key, selecting: selecting, ground: ground)
            }
        }
    }

    private func row(_ thread: MailThread, key: ListingKey?, selecting: Bool, ground: Color) -> some View {
        let id = thread.id
        let swipes = ThreadSwipes.row(thread, in: .inbox, swipes: swipeSettings.swipes, app: app) { snoozing = id }
        return Group {
            // MARK: Selection: a tap picks the row; it neither opens nor swipes.
            if selecting {
                SelectingRow(id: id) { ThreadRow(thread: thread) }
            } else {
                ThreadLink(id: id) {
                    ThreadRow(thread: thread)
                }
                .buttonStyle(.plain)
                .contextMenu {
                    ThreadRowMenu(thread: thread, mailbox: .inbox, labelling: $labelling, deleting: $deleting, sorting: $sorting, select: key.map { key -> () -> Void in
                        { withAnimation(.smooth(duration: 0.25)) { app.beginSelecting(in: key, with: id) } }
                    })
                }
            }
        }
        // Over the buttons as it slides away from them.
        .background(ground)
        .swipeRow(
            id: ThreadSwipes.key(id),
            openRow: $openRow,
            leading: selecting ? [] : swipes.leading,
            trailing: selecting ? [] : swipes.trailing,
            fullSwipeLeading: swipes.fullSwipeLeading && !selecting,
            fullSwipeTrailing: swipes.fullSwipeTrailing && !selecting
        )
    }
}
