import SwiftUI

/// An iPhone Duo's open screen (Figma: 📱 iPhone Duo, Open landscape and Open portrait),
/// and any window from 600 to 900 pt wide: the list and the thread side by side.
///
/// - Landscape: the list fills the half left of the crease, with the tab bar and Compose
///   under it; the thread fills the right half.
/// - Portrait: the list is 300 pt wide beside the thread, the tab bar and Compose across
///   the bottom of both.
///
/// The Sidebar button over the thread hides the list (and the tab bar with it) for the
/// thread alone, its text in a 560 pt column centred on the screen. On Mailboxes, the
/// thread's side lists the account's inbox; choosing a thread there goes back to Inbox.
struct DuoSplitView: View {
    @Environment(AppModel.self) private var app
    /// The window's size, safe areas included.
    @State private var window: CGSize?
    /// Debug builds open Mailboxes at launch, for screenshots: `-Tab mailboxes`.
    @State private var choice = DuoTabChoice.tab(DemoLaunch.string("Tab") == "mailboxes" ? .mailboxes : .inbox)
    /// The thread open beside the list.
    @State private var selection: MailThread.ID? = DuoSplitView.openedAtLaunch
    /// The list is on screen; the Sidebar button hides it.
    @State private var showsList = DemoLaunch.string("DuoList") != "hidden"
    /// On Mailboxes, the mailbox listed beside them (the account's Inbox until one is chosen).
    @State private var mailbox: ListingKey?

    var body: some View {
        @Bindable var app = app
        Group {
            if let window {
                layout(window: window, posture: DuoPosture(window: window) ?? .portrait)
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        .background(Color.bgList.ignoresSafeArea())
        .onWindowSizeChange { window = $0 }
        // A tapped notification's thread opens beside the Inbox.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            guard let notified else { return }
            choice = .tab(.inbox)
            selection = notified.id
            app.notifiedThread = nil
        }
        // Done, trashed or snoozed: the thread has left the inbox, and its side empties.
        .onChange(of: selection.flatMap { app.thread($0) } == nil) { _, isGone in
            if isGone { selection = nil }
        }
        .sheet(isPresented: $app.isSearching) { SearchView() }
    }

    @ViewBuilder
    private func layout(window: CGSize, posture: DuoPosture) -> some View {
        let listWidth = posture.listWidth(window: window)
        let sky = DuoSky(window: window, posture: posture, isOn: isInboxZero)
        if !showsList {
            detail(window: window, sky: sky, origin: .zero)
                // Its actions stay on the right half, where they are beside the list.
                .environment(\.threadActionsLeading, posture == .landscape ? listWidth + 1 : 0)
        } else {
            switch posture {
            case .landscape:
                HStack(spacing: 0) {
                    tabs { column($0, sky: sky) }
                        .frame(width: listWidth)
                    divider
                    detail(window: window, sky: sky, origin: CGPoint(x: listWidth + 1, y: 0))
                }
            case .portrait:
                tabs { tab in
                    HStack(spacing: 0) {
                        column(tab, sky: sky)
                            .frame(width: listWidth)
                            .environment(\.inboxHeaderIsNarrow, true)
                            .environment(\.inboxHeaderTitleLeads, true)
                        divider
                        // The tab's own sky shows through (below).
                        detail(window: window, sky: DuoSky(window: window, posture: posture, isOn: false, isClear: isInboxZero), origin: .zero)
                            // Its actions (03 · Thread · Open portrait: Actions · Compact)
                            // float over the tab bar, which stays under both columns (a
                            // thread slides it away on the iPhone).
                            .environment(\.threadActionsAreCompact, true)
                            .environment(\.keepsTabBar, true)
                    }
                    .background { sky.at(.zero) }
                }
            }
        }
    }

    /// 07 · Inbox zero: the Inbox is empty, and listed.
    private var isInboxZero: Bool {
        choice == .tab(.inbox) && app.inboxThreads.isEmpty && app.inboxListing?.isListed == true
    }

    /// The line between the list and the thread (Figma: Divider, border/subtle); none
    /// across Inbox zero's sky.
    private var divider: some View {
        Rectangle()
            .fill(Color.borderSubtle)
            .frame(width: 1)
            .ignoresSafeArea()
            .background { DuoSky(window: window ?? .zero, posture: DuoPosture(window: window ?? .zero) ?? .portrait, isOn: isInboxZero).at(.zero) }
            .opacity(isInboxZero ? 0 : 1)
    }

    // MARK: Tabs

    /// Inbox and Mailboxes in the system's Liquid Glass tab bar, and Compose beside it, as
    /// on the iPhone (`MainTabView`), around what `content` shows for a tab.
    private func tabs<Content: View>(@ViewBuilder content: @escaping (AppTab) -> Content) -> some View {
        TabView(selection: $choice) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: DuoTabChoice.tab(tab)) {
                    content(tab)
                        .toasts()
                } label: {
                    Label { Text(tab.title) } icon: { Image(tab.icon.rawValue) }
                }
            }
            Tab(value: DuoTabChoice.compose, role: .search) {
                Color.clear
            } label: {
                Label { Text("Compose") } icon: { Image(NimbraIcon.compose.rawValue) }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // The floating bar at the bottom, as on the iPhone, also on an iPad's mid widths.
        .environment(\.horizontalSizeClass, .compact)
        // Choosing Compose opens the composer and leaves the tab as it was.
        .onChange(of: choice) { previous, chosen in
            guard chosen == .compose else { return }
            choice = previous
            Task { await app.compose() }
        }
    }

    /// The list's side of a tab: the Inbox, or Mailboxes as on the iPhone.
    @ViewBuilder
    private func column(_ tab: AppTab, sky: DuoSky) -> some View {
        switch tab {
        case .inbox:
            // Only the title over the sky once the whole Inbox is empty (07 · Inbox zero ·
            // Open); an empty category keeps its chips, to go back to the others.
            DuoInboxColumn(selection: $selection, showsChips: true, sky: sky.at(.zero))
                .environment(\.inboxZeroIsBare, true)
        case .mailboxes:
            // A mailbox opens beside them, not over them.
            MailboxesView()
                .environment(\.opensMailbox) { key in mailbox = key }
        }
    }

    // MARK: Thread

    /// The thread's side (its top left at `origin` on the screen): the thread open in the
    /// Inbox (or nothing yet), or on Mailboxes the account's inbox, whose threads open in
    /// the Inbox.
    private func detail(window: CGSize, sky: DuoSky, origin: CGPoint) -> some View {
        detailContent(window: window, sky: sky, origin: origin)
    }

    @ViewBuilder
    private func detailContent(window: CGSize, sky: DuoSky, origin: CGPoint) -> some View {
        switch choice {
        case .tab(.mailboxes):
            // Its threads open in this column, over its list.
            // All inboxes, picked in Mailboxes (this run or the last), until another is chosen.
            if let mailbox = mailbox ?? (app.showsEveryAccount ? .allInboxes : nil) {
                NavigationStack {
                    MailboxListView(key: mailbox)
                        .navigationDestination(for: MailThread.ID.self) { id in
                            ThreadView(id: id)
                        }
                }
                .id(mailbox)
            } else {
                DuoInboxColumn(selection: nil, showsChips: true, sky: Color.bgList.ignoresSafeArea())
                    // The account is chosen on Mailboxes beside it (06 · Mailboxes · Open).
                    .environment(\.inboxHeaderHidesAccount, true)
            }
        default:
            if let selection {
                NavigationStack {
                    ThreadView(id: selection)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) { sidebarButton }
                        }
                }
                // The thread alone: its text in a 560 pt column centred on the screen.
                .modifier(ReadingColumn(isActive: !showsList, window: window, posture: DuoPosture(window: window) ?? .portrait))
                .id(selection)
            } else {
                sky.at(origin)
            }
        }
    }

    /// Hides the list for the thread alone, or brings it back.
    private var sidebarButton: some View {
        Button {
            withAnimation(.smooth) { showsList.toggle() }
        } label: {
            Label {
                Text(showsList ? "Hide list" : "Show list")
            } icon: {
                Icon(.sidebar)
            }
        }
    }
}

/// What the Duo's tab bar offers: a tab, or Compose.
private enum DuoTabChoice: Hashable {
    case tab(AppTab)
    case compose
}

/// Behind a column: the list's background, or at Inbox zero the screen's one sky
/// (07 · Inbox zero · Open landscape and portrait), laid out on the whole screen and
/// showing the part behind the column, so the columns make one picture.
private struct DuoSky {
    let window: CGSize
    let posture: DuoPosture
    let isOn: Bool
    /// Nothing at all: what is behind shows through.
    var isClear = false

    /// The sky behind a column whose top left is at `origin` on the screen.
    func at(_ origin: CGPoint) -> some View {
        (isClear ? Color.clear : Color.bgList)
            .overlay(alignment: .topLeading) {
                if isOn {
                    InboxZeroView(layout: posture == .landscape ? .duoLandscape(listWidth: posture.listWidth(window: window)) : .duoPortrait)
                        .frame(width: window.width, height: window.height)
                        .offset(x: -origin.x, y: -origin.y)
                }
            }
            .clipped()
            .ignoresSafeArea()
    }
}

/// The Inbox's list beside the thread: its rows select the thread instead of opening it,
/// the selected one highlighted (Figma: iOS/Thread Row · Selected). Without a selection
/// (the side of Mailboxes), a thread opens over the list, as on the iPhone.
private struct DuoInboxColumn<Sky: View>: View {
    let selection: Binding<MailThread.ID?>?
    /// The Split Inbox's chips (none at Inbox zero, 07 · Inbox zero · Open).
    let showsChips: Bool
    /// Behind the list (Inbox zero's sky on the Inbox tab).
    let sky: Sky
    /// The threads opened over the list, without a selection.
    @State private var opened: [MailThread.ID] = []
    /// The header row over the stack, as on the iPhone.
    @State private var header = InboxHeader(reservesSpace: true)
    @Environment(AppModel.self) private var app

    var body: some View {
        NavigationStack(path: $opened) {
            InboxList(showsChips: showsChips, showsInboxZero: false)
                // The whole column, also when the list has nothing to show.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { sky }
                .navigationTitle("Inbox")
                .toolbarTitleDisplayMode(.inline)
                .inboxHeader(.list)
        }
        .environment(\.selectedThread, selection.map { .some($0.wrappedValue) } ?? nil)
        // With a thread beside it, rows pick it there; otherwise they open it over the list.
        .environment(\.selectThread, selection.map { selection in { selection.wrappedValue = $0 } })
        .environment(header)
        .overlay(alignment: .top) {
            headerRow
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { header.reservedHeight = $0 }
        }
        .animation(.smooth(duration: 0.25), value: app.isSelecting(in: app.inboxKey))
    }

    @ViewBuilder
    private var headerRow: some View {
        // MARK: Selection: Cancel, how many, Select all, as on the iPhone.
        if app.isSelecting(in: app.inboxKey), opened.isEmpty {
            SelectionHeaderRow()
                .accessibilitySortPriority(1)
                .transition(.opacity)
        } else {
            InboxHeaderRow(header: header) {
                if !opened.isEmpty { opened.removeLast() }
            } listLeading: {
                InboxToolbar.Account()
            } listTitle: {
                InboxToolbar.Title(wrapsAtAccessibilitySizes: true)
            } listFirst: {
                InboxToolbar.Search()
            } listSecond: {
                InboxToolbar.More()
            }
            .accessibilitySortPriority(1)
        }
    }
}

/// The thread alone on the screen: its scrolling text in a 560 pt column (Figma: 03 ·
/// Thread · Open portrait, Content at 33 of 626, centred; Open landscape, at 149 of 890,
/// 16 pt left of centre, clear of the status column).
private struct ReadingColumn: ViewModifier {
    let isActive: Bool
    let window: CGSize
    let posture: DuoPosture
    /// The column's width inside its safe area (the screen's, less the status column).
    @State private var width: CGFloat = 0
    private static let textWidth: CGFloat = 560
    /// The thread's own sides.
    private static let threadPadding: CGFloat = 20
    private static let landscapeShift: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .contentMargins(.leading, isActive ? max(0, textX - Self.threadPadding) : 0, for: .scrollContent)
            .contentMargins(.trailing, isActive ? max(0, width - (textX + Self.textWidth) - Self.threadPadding) : 0, for: .scrollContent)
    }

    /// Where the text starts on the screen.
    private var textX: CGFloat {
        window.width / 2 - Self.textWidth / 2 - (posture == .landscape ? Self.landscapeShift : 0)
    }
}

extension View {
    /// Notices (sending, undo) just above the tab bar, as on the iPhone.
    fileprivate func toasts() -> some View {
        modifier(ToastInset())
    }
}

private struct ToastInset: ViewModifier {
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    // MARK: First sync: where the toast sits, while none is up.
                    if app.toast == nil { FirstSyncNotice(key: app.inboxKey) }
                    if let toast = app.toast {
                        ToastView(toast: toast) { action in
                            Task { await app.run(action) }
                        }
                        .id(toast.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .animation(.smooth(duration: 0.25), value: app.toast)
    }
}

extension DuoSplitView {
    /// Debug builds open a sample thread beside the list at launch, for screenshots:
    /// `-Open launch` (`-DuoList hidden` for the thread alone).
    private static var openedAtLaunch: MailThread.ID? {
        DemoLaunch.string("Open").map { MailThread.ID(account: SampleData.work.id, thread: $0) }
    }
}
