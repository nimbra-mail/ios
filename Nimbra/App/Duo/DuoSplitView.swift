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
/// thread's side lists the chosen mailbox.
struct DuoSplitView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The window's size, safe areas included.
    @State private var window: CGSize?
    @State private var windowToastAlignment = ToastAlignment()
    @State private var toastTop: CGFloat?
    @Binding var navigation: MailboxNavigation
    @State private var pulled: CGFloat = 0
    /// The list is on screen; the Sidebar button hides it.
    @State private var showsList = DemoLaunch.string("DuoList") != "hidden"

    var body: some View {
        Group {
            if let window {
                layout(window: window, posture: DuoPosture(window: window) ?? .portrait)
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        .background(Color.bgList.ignoresSafeArea())
        .onWindowSizeChange { window = $0 }
        .onGeometryChange(for: ToastAlignment.self) { proxy in
            .window(leadingInset: proxy.safeAreaInsets.leading, trailingInset: proxy.safeAreaInsets.trailing)
        } action: { windowToastAlignment = $0 }
        // A tapped notification's thread opens beside the Inbox.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            guard let notified else { return }
            navigation.tab = .inbox
            navigation.inboxThread = notified.id
            app.notifiedThread = nil
        }
        // The Inbox lists another inbox: a group left open in the one before goes, also while
        // Mailboxes is shown.
        .onChange(of: app.inboxKey) { _, key in navigation.leaveInboxGroup(for: key) }
        // Done, trashed or snoozed: the thread has left the inbox. Bring the list
        // and its Undo toast back if the thread was on its own.
        .onChange(of: navigation.inboxThread.flatMap { app.thread($0) } == nil) { _, isGone in
            if isGone {
                if !showsList { setList(shown: true) }
                navigation.inboxThread = nil
            }
        }
    }

    @ViewBuilder
    private func layout(window: CGSize, posture: DuoPosture) -> some View {
        let listWidth = posture.listWidth(window: window)
        let sky = DuoSky(window: window, posture: posture, isOn: isInboxZero, pull: pulled)
        if !showsList {
            detail(window: window, sky: sky, origin: .zero)
                // Its actions stay on the right half, where they are beside the list.
                .environment(\.threadActionsLeading, posture == .landscape ? listWidth + 1 : 0)
        } else {
            switch posture {
            case .landscape:
                HStack(spacing: 0) {
                    tabs(showsToast: false) { column($0, sky: sky) }
                        .frame(width: listWidth)
                    divider
                    detail(window: window, sky: sky, origin: CGPoint(x: listWidth + 1, y: 0))
                }
                .overlay(alignment: .bottom) {
                    if let toast = app.windowToast {
                        // At the height it has above the list's 62 pt floating tab bar, so
                        // it also clears the reader's actions, which sit level with that bar,
                        // and Inbox zero's tab bar when the sky spans both columns.
                        ToastView(toast: toast, bottomGap: ToastView.gapAboveBar + 62) { action in
                            Task { await app.run(action) }
                        }
                        .environment(\.toastAlignment, isInboxZero ? windowToastAlignment : ToastAlignment(shift: listWidth + 1))
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toastTop = $0 }
                        .id(toast.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .environment(\.inboxZeroToastTop, app.windowToast == nil ? nil : toastTop)
                .animation(.smooth(duration: 0.25), value: app.windowToast)
            case .portrait:
                tabs { tab in
                    // At Inbox zero the sky fills both columns. Let the list be pulled
                    // across that same space, while its header and chips keep their place.
                    let fillsInbox = isInboxZero && navigation.inboxThread == nil
                    HStack(spacing: 0) {
                        column(tab, sky: sky, headerWidth: listWidth)
                            .frame(width: fillsInbox ? nil : listWidth)
                            .environment(\.inboxHeaderIsNarrow, true)
                            .environment(\.inboxHeaderTitleLeads, true)
                        if !fillsInbox {
                            divider
                            // The tab's own sky shows through (below).
                            detail(window: window, sky: DuoSky(window: window, posture: posture, isOn: false, isClear: isInboxZero), origin: .zero)
                                // Its actions float over the tab bar, across both columns.
                                .environment(\.threadActionsAreCompact, true)
                        }
                    }
                    .background { sky.at(.zero) }
                }
                .environment(\.toastAlignment, windowToastAlignment)
            }
        }
    }

    /// 07 · Inbox zero: the Inbox is empty, and listed.
    private var isInboxZero: Bool {
        navigation.tab == .inbox && app.inboxThreads.isEmpty && app.inboxListing?.isListed == true && app.waitingMail(in: app.inboxKey).isEmpty
            && app.inboxAccountsToSignIn.isEmpty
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
    private func tabs<Content: View>(showsToast: Bool = true, @ViewBuilder content: @escaping (AppTab) -> Content) -> some View {
        TabView(selection: Binding {
            DuoTabChoice.tab(navigation.tab)
        } set: { chosen in
            switch chosen {
            case .tab(let tab):
                navigation.tab = tab
                if tab == .mailboxes, navigation.mailboxPath.isEmpty, app.showsEveryAccount {
                    navigation.mailbox = .allInboxes
                }
            case .compose:
                Task { await app.compose() }
            }
        }) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: DuoTabChoice.tab(tab)) {
                    content(tab)
                        .modifier(ToastInset(showsToast: showsToast))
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
    }

    /// The list's side of a tab: the Inbox, or Mailboxes as on the iPhone.
    @ViewBuilder
    private func column(_ tab: AppTab, sky: DuoSky, headerWidth: CGFloat? = nil) -> some View {
        switch tab {
        case .inbox:
            // The bare Inbox zero has no account or chips; an empty category keeps its
            // chips, to go back to the others.
            DuoInboxColumn(selection: $navigation.inboxThread, showsChips: true, sky: sky.at(.zero), pulled: $pulled, headerWidth: headerWidth, showsGatekeeper: $navigation.showsInboxGatekeeper, inboxGroup: $navigation.inboxGroup)
                .environment(\.inboxZeroIsBare, true)
        case .mailboxes:
            // A mailbox opens beside them, not over them.
            MailboxesView(path: .constant([]))
                .environment(\.opensMailbox) { page in
                    if navigation.mailboxPath.first != page { navigation.mailboxPath = [page] }
                }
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
        switch navigation.tab {
        case .mailboxes:
            // A mailbox's threads open in this column, over its list; Scheduled's in Compose.
            // All inboxes, picked in Mailboxes (this run or the last), until another is chosen.
            if let scheduled = navigation.scheduled {
                NavigationStack { ScheduledView(list: scheduled) }
                    .id(scheduled)
            } else if navigation.showsTemplates {
                NavigationStack { TemplatesView() }
            } else if let mailbox = navigation.mailbox ?? (app.showsEveryAccount ? .allInboxes : nil) {
                NavigationStack(path: pages(over: mailbox)) {
                    MailboxListView(key: mailbox)
                        .navigationDestination(for: MailboxNavigation.MailboxPage.self) { page in
                            switch page {
                            case .thread(let id):
                                let asks = navigation.mailboxPages.contains(.gatekeeper)
                                ThreadReader(id: id, source: asks ? nil : .list(.listing(mailbox))).environment(\.asksAboutSender, asks)
                            case .gatekeeper: GatekeeperView(key: mailbox)
                            case .senderGroup(let ref): SenderGroupView(ref: ref)
                            case .mailbox, .scheduled, .templates: EmptyView()
                            }
                        }
                }
                .environment(\.pushesMailboxPages, true)
                .environment(\.gatekeeper, GatekeeperPlace(key: mailbox, pages: pages(over: mailbox)))
                .id(mailbox)
            } else {
                DuoInboxColumn(selection: Binding(get: { nil }, set: { id in
                    // Opening from the account's default Inbox beside Mailboxes makes that
                    // mailbox and thread available to the other layouts, too.
                    guard let id, let key = app.inboxKey else { return }
                    navigation.mailbox = key
                    navigation.mailboxThreadPath = [id]
                }), showsChips: true, sky: Color.bgList.ignoresSafeArea(), pulled: $pulled)
                    // The account is chosen on Mailboxes beside it (06 · Mailboxes · Open).
                    .environment(\.inboxHeaderHidesAccount, true)
            }
        case .inbox:
            if let selection = navigation.inboxThread {
                NavigationStack {
                    ThreadReader(id: selection, source: navigation.showsInboxGatekeeper ? nil : .list(.inbox)) {
                        navigation.inboxThread = $0
                    }
                        .environment(\.asksAboutSender, navigation.showsInboxGatekeeper)
                        .environment(\.gatekeeper, GatekeeperPlace(
                            key: app.inboxKey, open: {}, leaveThread: { navigation.inboxThread = nil },
                            close: { navigation.showsInboxGatekeeper = false }
                        ))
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

    /// The stack over a mailbox's list. All inboxes shown because it was last time becomes the
    /// mailbox picked once something opens over it.
    private func pages(over mailbox: ListingKey) -> Binding<[MailboxNavigation.MailboxPage]> {
        Binding {
            navigation.mailboxPages
        } set: { pages in
            if navigation.mailbox == nil, !pages.isEmpty { navigation.mailbox = mailbox }
            navigation.mailboxPages = pages
        }
    }

    /// Hides the list for the thread alone, or brings it back.
    private var sidebarButton: some View {
        Button {
            setList(shown: !showsList)
        } label: {
            Label {
                Text(showsList ? "Hide list" : "Show list")
            } icon: {
                Icon(.sidebar)
            }
        }
    }

    private func setList(shown: Bool) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth) { showsList = shown }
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
    var pull: CGFloat = 0

    /// The sky behind a column whose top left is at `origin` on the screen.
    func at(_ origin: CGPoint) -> some View {
        (isClear ? Color.clear : Color.bgList)
            .overlay(alignment: .topLeading) {
                if isOn {
                    InboxZeroView(layout: posture == .landscape ? .duoLandscape(listWidth: posture.listWidth(window: window)) : .duoPortrait, pull: pull)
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
    @Binding var selection: MailThread.ID?
    /// The Split Inbox's chips (none at Inbox zero, 07 · Inbox zero · Open).
    let showsChips: Bool
    /// Behind the list (Inbox zero's sky on the Inbox tab).
    let sky: Sky
    @Binding var pulled: CGFloat
    /// The Inbox header and chips stay over the list's usual portrait column.
    var headerWidth: CGFloat?
    /// Gatekeeper is open over the list; nil where its threads have no reader beside them.
    var showsGatekeeper: Binding<Bool>?
    /// The sender group open over the list; nil beside Mailboxes, where the column keeps its own.
    var inboxGroup: Binding<SenderGroupRef?>?
    /// The header row over the stack, as on the iPhone.
    @State private var header = InboxHeader(reservesSpace: true)
    @State private var ownGroup: SenderGroupRef?
    @Environment(AppModel.self) private var app

    private var group: Binding<SenderGroupRef?> { inboxGroup ?? $ownGroup }

    /// The open group as the stack's page.
    private var path: Binding<[MailboxNavigation.MailboxPage]> {
        Binding {
            group.wrappedValue.map { [.senderGroup($0)] } ?? []
        } set: { pages in
            group.wrappedValue = pages.lazy.compactMap { page in
                if case .senderGroup(let ref) = page { ref } else { nil }
            }.first
        }
    }

    var body: some View {
        NavigationStack(path: path) {
            InboxList(showsChips: showsChips, showsInboxZero: false, chipsWidth: headerWidth, pulled: $pulled)
                // The whole column, also when the list has nothing to show.
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background { sky }
                .navigationTitle("Inbox")
                .toolbarTitleDisplayMode(.inline)
                .inboxHeader(.list)
                .navigationDestination(isPresented: showsGatekeeper ?? .constant(false)) {
                    GatekeeperView(key: app.inboxKey).inboxHeader(.gatekeeper)
                }
                .navigationDestination(for: MailboxNavigation.MailboxPage.self) { page in
                    if case .senderGroup(let ref) = page { SenderGroupView(ref: ref) }
                }
        }
        .environment(\.pushesMailboxPages, true)
        .environment(\.gatekeeper, showsGatekeeper.map { shows in
            GatekeeperPlace(key: app.inboxKey, open: { shows.wrappedValue = true }, leaveThread: { selection = nil }, close: { shows.wrappedValue = false })
        })
        .environment(\.selectedThread, .some(selection))
        .environment(\.selectThread) { selection = $0 }
        .environment(header)
        .overlay(alignment: .topLeading) {
            headerRow
                .frame(width: headerWidth, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { header.reservedHeight = $0 }
        }
        .animation(.smooth(duration: 0.25), value: app.isSelecting(in: app.inboxKey))
    }

    @ViewBuilder
    private var headerRow: some View {
        // MARK: Selection: Cancel, how many, Select all, as on the iPhone.
        if app.isSelecting(in: app.inboxKey) {
            SelectionHeaderRow()
                .accessibilitySortPriority(1)
                .transition(.opacity)
        } else {
            InboxHeaderRow(header: header) {
                if group.wrappedValue == nil { showsGatekeeper?.wrappedValue = false } else { group.wrappedValue = nil }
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

private struct ToastInset: ViewModifier {
    let showsToast: Bool
    @Environment(AppModel.self) private var app
    @State private var toastTop: CGFloat?
    @Environment(\.inboxZeroToastTop) private var inheritedToastTop

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 0) {
                    // MARK: First sync: where the toast sits, while none is up.
                    if app.windowToast == nil { FirstSyncNotice(key: app.inboxKey) }
                    if showsToast, let toast = app.windowToast {
                        ToastView(toast: toast) { action in
                            Task { await app.run(action) }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toastTop = $0 }
                        .id(toast.id)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
            }
            .environment(\.inboxZeroToastTop, showsToast ? (app.windowToast == nil ? nil : toastTop) : inheritedToastTop)
            .animation(.smooth(duration: 0.25), value: app.windowToast)
    }
}
