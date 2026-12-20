import SwiftUI

/// 02 · Inbox: the account's inbox (a Gmail account's split by category), newest first,
/// every thread or only the unread ones (the Filter); Inbox zero when it is empty.
struct InboxView: View {
    @Environment(AppModel.self) private var app
    // MARK: Reading
    /// Debug builds open a sample thread at launch, for screenshots: `-Open launch`.
    @State private var path: [MailThread.ID] = InboxView.openedAtLaunch
    /// The header row over the stack, morphing between the Inbox's items and a thread's.
    @State private var header = InboxHeader()
    /// No chips over a bare Inbox zero (the iPhone Duo's cover, `inboxZeroIsBare`).
    @Environment(\.inboxZeroIsBare) private var zeroIsBare
    @Environment(\.usesDuoSideReaderToolbar) private var usesDuoSideReaderToolbar
    /// The Inbox tab tapped while open: back to the list, or up to its top.
    @Environment(\.tabReselections) private var reselections
    @State private var scroll = ScrollPosition(edge: .top)
    /// How far the list is pulled down: Inbox zero's words come down with it.
    @State private var pulled: CGFloat = 0

    var body: some View {
        @Bindable var app = app
        let threads = app.inboxThreads
        let shown = app.inboxFilter.apply(threads)
        let listing = app.inboxListing
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if app.inboxHasSplit, !(zeroIsBare && app.isWholeInboxZero) {
                        SplitChips()
                            .padding(.top, 12)
                            .padding(.bottom, 16)
                    }
                    if !threads.isEmpty {
                        // All or Unread is chosen under More (`InboxToolbar`).
                        Color.clear.frame(height: app.inboxHasSplit ? 0 : 12)
                        if shown.isEmpty {
                            Text("No unread mail")
                                .nimbraText(.footnote)
                                .foregroundStyle(Color.textTertiary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 40)
                        }
                        ThreadSections(threads: shown)
                        if listing?.nextPage != nil {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.bottom, 24)
                                .task { await app.loadMoreInbox() }
                        }
                    } else if listing?.isListed == true {
                        // Inbox zero fills the screen behind the bar and chips (below).
                        EmptyView()
                    } else if app.isInEmptySpace, let space = app.shownSpace {
                        // MARK: Spaces: a Space with no account has no inbox yet.
                        EmptySpaceView(space: space)
                            .padding(.horizontal, FloatingChrome.margin)
                            .padding(.top, 12)
                    } else {
                        // Rows' shapes while the first page comes, then the rows over them.
                        LoadingRows()
                            .padding(.top, 4)
                            .transition(.opacity)
                    }
                }
            }
            .scrollPosition($scroll)
            // MARK: Selection: the actions' bar where the tab bar was.
            .selectsThreads(in: app.inboxKey, sitsOnTabBar: true)
            .animation(.smooth(duration: 0.3), value: threads.isEmpty)
            .pullToRefresh(pulled: $pulled) { await app.refreshInboxCountingNew() }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .scrolledBarBlur()
            // The whole screen, also with nothing in the list (no chips over Inbox zero),
            // so Inbox zero behind it is laid out on the screen.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if threads.isEmpty, listing?.isListed == true {
                    InboxZeroView(pull: pulled)
                } else {
                    Color.bgList
                        .ignoresSafeArea()
                }
            }
            .navigationTitle("Inbox")
            .toolbarTitleDisplayMode(.inline)
            // The bar's items are the header row's (below).
            .inboxHeader(.list)
            .navigationDestination(for: MailThread.ID.self) { id in
                ThreadView(id: id)
            }
        }
        .environment(header)
        // The bar's items, drawn over the stack so they stay in place and morph into a
        // thread's on a push (see `InboxHeader`).
        .overlay(alignment: .top) {
            if app.isSelecting(in: app.inboxKey), path.isEmpty {
                SelectionHeaderRow()
                    .accessibilitySortPriority(1)
                    .transition(.opacity)
            } else if !usesDuoSideReaderToolbar || path.isEmpty {
            InboxHeaderRow(header: header) {
                if !path.isEmpty { path.removeLast() }
            } listLeading: {
                InboxToolbar.Account()
            } listTitle: {
                InboxToolbar.Title()
            } listFirst: {
                InboxToolbar.Search()
            } listSecond: {
                InboxToolbar.More()
            }
            // Before the page under it, as the bar's items were.
            .accessibilitySortPriority(1)
            }
        }
        .animation(.smooth(duration: 0.25), value: app.isSelecting(in: app.inboxKey))
        // A tapped notification opens its thread here, as a tap on its row does.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            guard let notified else { return }
            path = [notified.id]
            app.notifiedThread = nil
            #if DEBUG
            // `-CloseThread YES` (with `-OpenThread first`): back to the Inbox a moment
            // later, as Back would, for checking the transition both ways.
            if DemoLaunch.bool("CloseThread") {
                Task {
                    try? await Task.sleep(for: .seconds(2.5))
                    if !path.isEmpty { path.removeLast() }
                }
            }
            #endif
        }
        .sheet(isPresented: $app.isSearching) { SearchView() }
        .onChange(of: reselections) {
            if !path.isEmpty {
                path.removeAll()
            } else {
                withAnimation(.smooth) { scroll.scrollTo(edge: .top) }
            }
        }
    }
}

extension InboxView {
    // MARK: Reading
    private static var openedAtLaunch: [MailThread.ID] {
        #if DEBUG
        if let thread = UserDefaults.standard.string(forKey: "Open") {
            return [MailThread.ID(account: SampleData.work.id, thread: thread)]
        }
        #endif
        return []
    }
}

#Preview {
    AdaptiveRoot().environment(AppModel.sample())
}
