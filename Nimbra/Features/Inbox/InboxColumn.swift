import SwiftUI

// MARK: A list beside its thread (iPad, iPhone Duo)

extension EnvironmentValues {
    /// In a list beside the thread (iPad, Duo): the thread shown there, which its row
    /// highlights (`ThreadRow`). Nil in a list that pushes its threads (the iPhone's).
    @Entry var selectedThread: MailThread.ID?? = nil
    /// In a list beside the thread: picks a row's thread for the column beside it. Rows are
    /// then buttons, not links, so nothing is pushed over the list. Nil where rows push.
    @Entry var selectThread: ((MailThread.ID) -> Void)? = nil
    /// The stack's pages are `MailboxNavigation.MailboxPage`s, which its rows' links push.
    @Entry var pushesMailboxPages = false
}

extension View {
    /// Keeps the thread shown beside the list in sight as it changes (the keyboard's next and
    /// previous thread): scrolled only as far as shows its row, so a tapped row stays put.
    func followsSelectedThread() -> some View {
        modifier(FollowsSelectedThread())
    }
}

private struct FollowsSelectedThread: ViewModifier {
    @Environment(\.selectedThread) private var selected

    func body(content: Content) -> some View {
        ScrollViewReader { proxy in
            content.onChange(of: selected.flatMap(\.self), initial: true) { previous, id in
                guard let id else { return }
                if previous == id {
                    proxy.scrollTo(id)
                } else {
                    withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(id) }
                }
            }
        }
    }
}

/// A thread's row: a button picking it where a column beside the list shows it
/// (`selectThread`), else a link pushing it.
struct ThreadLink<Label: View>: View {
    let id: MailThread.ID
    @ViewBuilder let label: Label
    @Environment(\.selectThread) private var select
    @Environment(\.pushesMailboxPages) private var pushesMailboxPages

    var body: some View {
        if let select {
            Button { select(id) } label: { label }
        } else if pushesMailboxPages {
            NavigationLink(value: MailboxNavigation.MailboxPage.thread(id)) { label }
        } else {
            NavigationLink(value: id) { label }
        }
    }
}

/// The inbox's list as 02 · Inbox draws it, for a column beside the thread: the split
/// inbox's chips (when the sidebar does not list the categories), the threads under TODAY
/// and EARLIER, more as it scrolls, pull to refresh, and Inbox zero behind it when it is
/// empty. No bar of its own: the column puts its own over it. Rows pick their thread inside
/// the column beside it (`selectThread`).
struct InboxList: View {
    /// The split inbox's chips above the threads; off when the sidebar lists the categories.
    var showsChips = true
    /// Inbox zero behind the empty list; off when the layout draws it behind every column.
    var showsInboxZero = true
    /// The chips remain in the usual list column when the empty sky fills the window.
    var chipsWidth: CGFloat? = nil
    @Environment(AppModel.self) private var app
    /// No chips over a bare Inbox zero (`inboxZeroIsBare`).
    @Environment(\.inboxZeroIsBare) private var zeroIsBare
    /// How far the list is pulled down: Inbox zero's words come down with it.
    @Binding var pulled: CGFloat

    var body: some View {
        let threads = app.inboxThreads
        let shown = app.inboxFilter.apply(threads)
        let listing = app.inboxListing
        let toSignIn = app.inboxAccountsToSignIn
        // In a category the chips stay: they are the way back to the whole inbox.
        let chips = showsChips && app.inboxHasSplit && (toSignIn.isEmpty || app.shownSplit != nil) && !(zeroIsBare && app.isWholeInboxZero)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if chips {
                    SplitChips()
                        .frame(width: chipsWidth, alignment: .leading)
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                }
                if toSignIn.isEmpty {
                    SignedOutLine(key: app.inboxKey, overZero: threads.isEmpty && listing?.isListed == true)
                        .padding(.top, chips ? 0 : 8)
                    GatekeeperLine(key: app.inboxKey, overZero: threads.isEmpty && listing?.isListed == true)
                        .padding(.top, chips ? 0 : 8)
                }
                if !toSignIn.isEmpty {
                    SignInList(
                        accounts: toSignIn, starts: { app.reconnecting = toSignIn.map(\.id) },
                        open: app.canOpenInbox ? { withAnimation(.smooth(duration: 0.3)) { app.reconnecting = [] } } : nil
                    )
                    .transition(.opacity)
                } else if !threads.isEmpty {
                    Color.clear.frame(height: chips ? 0 : 16)
                    if shown.isEmpty {
                        Text("No unread mail")
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                    ThreadSections(threads: shown)
                        // The rows' highlight sits 8 pt in from the column's edges.
                        .padding(.horizontal, 8)
                        .environment(\.listInset, 8)
                    if listing?.nextPage != nil {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 24)
                            .task { await app.loadMoreInbox() }
                    }
                } else if listing?.isUnavailable == true {
                    MessagesUnavailable { await app.refreshInbox() }
                } else if listing?.isListed != true {
                    // Rows' shapes while the first page comes, then the rows over them.
                    LoadingRows()
                        .padding(.horizontal, 8)
                        .padding(.top, chips ? 0 : 8)
                        .transition(.opacity)
                }
            }
            // An empty stack must still offer a full-width surface for the pull.
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .animation(.smooth(duration: 0.3), value: threads.isEmpty)
        .pullToRefresh(pulled: $pulled) { await app.refreshInboxCountingNew() }
        .scrollEdgeEffectStyle(.soft, for: .top)
        // MARK: Selection: the actions' bar at the list's foot (no tabs beside a thread).
        .selectsThreads(in: app.inboxKey, sitsOnTabBar: false)
        .followsSelectedThread()
        .background {
            if threads.isEmpty, listing?.isListed == true, toSignIn.isEmpty {
                if showsInboxZero { InboxZeroView(pull: pulled) }
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        // Rows pick their thread beside the list (`selectThread`), or open it over it.
        .navigationDestination(for: MailThread.ID.self) { id in
            ThreadView(id: id)
        }
    }
}
