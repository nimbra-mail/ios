import SwiftUI

/// 02 · Inbox: the account's inbox (a Gmail account's split by category), newest first,
/// every thread or only the unread ones (the Filter); Inbox zero when it is empty.
struct InboxView: View {
    @Environment(AppModel.self) private var app
    // MARK: Reading
    /// Gatekeeper and the window's open conversation, kept when the adaptive layout changes.
    @Binding var path: [MailboxNavigation.MailboxPage]
    /// The header row over the stack, morphing between the Inbox's items and a thread's.
    @State private var header: InboxHeader
    /// No chips over a bare Inbox zero (the iPhone Duo's cover, `inboxZeroIsBare`).
    @Environment(\.inboxZeroIsBare) private var zeroIsBare
    @Environment(\.usesDuoSideReaderToolbar) private var usesDuoSideReaderToolbar
    /// The Inbox tab tapped while open: back to the list, or up to its top.
    @Environment(\.tabReselections) private var reselections
    @State private var scroll = ScrollPosition(edge: .top)
    /// How far the list is pulled down: Inbox zero's words come down with it.
    @State private var pulled: CGFloat = 0
    /// Counts the times a notification or link asked for the thread the path has already, while
    /// its page had gone on to another one (`ThreadReader`): the page starts over on it.
    @State private var reopened = 0

    init(path: Binding<[MailboxNavigation.MailboxPage]>, reservesHeaderSpace: Bool = false) {
        _path = path
        _header = State(initialValue: InboxHeader(reservesSpace: reservesHeaderSpace))
    }

    var body: some View {
        let reopened = reopened
        let threads = app.inboxThreads
        let shown = app.inboxFilter.apply(threads)
        let listing = app.inboxListing
        let toSignIn = app.inboxAccountsToSignIn
        // In a category the strip stays: it is the way back to the whole inbox.
        let hasStrip = app.inboxHasSplit && (toSignIn.isEmpty || app.shownSplit != nil) && !(zeroIsBare && app.isWholeInboxZero)
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if hasStrip { CategoryStripRoom() }
                    if toSignIn.isEmpty {
                        SignedOutCard(key: app.inboxKey)
                            .padding(.top, app.inboxHasSplit ? 0 : 8)
                        GatekeeperLine(key: app.inboxKey, overZero: threads.isEmpty && listing?.isListed == true)
                            .padding(.top, app.inboxHasSplit ? 0 : 8)
                    }
                    if !toSignIn.isEmpty {
                        SignInList(
                            accounts: toSignIn, starts: { app.reconnecting = toSignIn.map(\.id) },
                            open: app.canOpenInbox ? { withAnimation(.smooth(duration: 0.3)) { app.reconnecting = [] } } : nil
                        )
                        .transition(.opacity)
                    } else if !threads.isEmpty {
                        // All or Unread is chosen under More (`InboxToolbar`).
                        Color.clear.frame(height: app.inboxHasSplit ? 0 : 12)
                        VStack(alignment: .leading, spacing: 0) {
                            if shown.isEmpty { NoUnreadMail() }
                            ThreadSections(threads: shown, more: app.inboxKey)
                        }
                        .overlay(alignment: .topTrailing) { if hasStrip { UnreadLine() } }
                    } else if listing?.isListed == true {
                        // Inbox zero fills the screen behind the bar and chips (below).
                        EmptyView()
                    } else if app.isInEmptySpace, let space = app.shownSpace {
                        // MARK: Spaces: a Space with no account has no inbox yet.
                        EmptySpaceView(space: space)
                            .padding(.horizontal, FloatingChrome.margin)
                            .padding(.top, 12)
                    } else if listing?.isUnavailable == true {
                        MessagesUnavailable { await app.refreshInbox() }
                    } else {
                        // Rows' shapes while the first page comes, then the rows over them.
                        LoadingRows()
                            .padding(.top, 4)
                            .transition(.opacity)
                    }
                }
                // Keep the scroll view as wide as the screen even without rows or chips.
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollPosition($scroll)
            .wakesListEnd()
            // MARK: Selection: the actions' bar where the tab bar was.
            .selectsThreads(in: app.inboxKey, sitsOnTabBar: true)
            .animation(.smooth(duration: 0.3), value: threads.isEmpty)
            .pullToRefresh(pulled: $pulled) { await app.refreshInboxCountingNew() }
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .scrolledBarBlur(firms: !hasStrip)
            .categoryStrip(isShown: hasStrip)
            // The whole screen, also with nothing in the list (no chips over Inbox zero),
            // so Inbox zero behind it is laid out on the screen.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background {
                if threads.isEmpty, listing?.isListed == true, toSignIn.isEmpty {
                    InboxZeroView(pull: pulled)
                } else {
                    Color.bgList
                        .ignoresSafeArea()
                }
            }
            .senderGroupAlerts(app.inboxKey)
            .navigationTitle("Inbox")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                if usesDuoSideReaderToolbar && !app.isSelecting(in: app.inboxKey) {
                    InboxToolbar.SideActions()
                }
            }
            // The header row draws the account and title, and the controls on ordinary iPhones.
            .inboxHeader(.list)
            .navigationDestination(for: MailboxNavigation.MailboxPage.self) { page in
                switch page {
                case .thread(let id):
                    let asks = path.contains(.gatekeeper)
                    ThreadReader(id: id, source: asks ? nil : .list(.inbox))
                        .id(reopened)
                        .environment(\.asksAboutSender, asks)
                case .gatekeeper: GatekeeperView(key: app.inboxKey).inboxHeader(.gatekeeper)
                case .senderGroup(let ref): SenderGroupView(ref: ref)
                case .mailbox, .scheduled, .templates: EmptyView()
                }
            }
        }
        .environment(\.pushesMailboxPages, true)
        .environment(\.gatekeeper, GatekeeperPlace(
            key: app.inboxKey, open: { path = [.gatekeeper] }, leaveThread: { path = [.gatekeeper] }, close: { path = [] }
        ))
        .environment(header)
        // The bar's items, drawn over the stack so they stay in place and morph into a
        // thread's on a push (see `InboxHeader`).
        .overlay(alignment: .top) {
            Group {
                if app.isSelecting(in: app.inboxKey), path.isEmpty || app.selection?.sender != nil {
                    SelectionHeaderRow()
                        .accessibilitySortPriority(1)
                        .transition(.opacity)
                } else if !usesDuoSideReaderToolbar || path.isEmpty {
                    InboxHeaderRow(header: header, listActionsOnSide: usesDuoSideReaderToolbar) {
                        if !path.isEmpty { path.removeLast() }
                    } listLeading: {
                        InboxToolbar.Account()
                    } listTitle: {
                        InboxToolbar.Title(wrapsAtAccessibilitySizes: header.reservesSpace)
                    } listFirst: {
                        InboxToolbar.Search()
                    } listSecond: {
                        InboxToolbar.More()
                    }
                    // Before the page under it, as the bar's items were.
                    .accessibilitySortPriority(1)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                if header.reservesSpace { header.reservedHeight = $0 }
            }
        }
        .animation(.smooth(duration: 0.25), value: app.isSelecting(in: app.inboxKey))
        // A tapped notification opens its thread here, as a tap on its row does.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            guard let notified else { return }
            if path.last == .thread(notified.id), app.steppedThread?.from == notified.id { reopened += 1 }
            path = [.thread(notified.id)]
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
        // Another box, too: the strip chooses it from anywhere in the list.
        .onChange(of: app.shownSplit) { scroll.scrollTo(edge: .top) }
        // Another Space's mail starts at its newest.
        .onChange(of: app.activeSpace) { scroll.scrollTo(edge: .top) }
        .onChange(of: reselections) {
            if !path.isEmpty {
                path.removeAll()
            } else {
                withAnimation(.smooth) { scroll.scrollTo(edge: .top) }
            }
        }
    }
}

#Preview {
    AdaptiveRoot().environment(AppModel.sample())
}
