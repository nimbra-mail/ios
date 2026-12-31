import NimbraCore
import SwiftUI

/// The Inbox and the other folders, with the app's own Liquid Glass bar over them
/// (`PhoneTabBarView`): the button that names the folder open and brings the others up, Search
/// and Compose in a pill (Inbox, Mailboxes and Compose on the upright Duo), and the Spaces beside it. Compose
/// opens the composer; it is never a tab of its own. The system's `TabView` keeps each tab's
/// page and stack, its bar hidden: that one cannot fold into an icon.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var navigation: MailboxNavigation
    /// On the unfolded Duo in portrait, Mailboxes opens as a floating sidebar. The Spaces are
    /// at its foot, one tap away, and it follows a switch with the list it shows, so the bar
    /// has no Space button here.
    var usesFloatingSidebar = false
    @State private var showsSidebar = false
    @State private var bar = PhoneTabBar()
    /// The bottom safe area (the home indicator's), the keyboard left out.
    @State private var bottomInset: CGFloat = 0
    /// The width inside the safe area: narrower than an iPhone in an iPhone Duo's Split View.
    @State private var width: CGFloat?
    /// The whole window's, safe areas included: wider than any iPhone on the Duo's cover.
    @State private var windowWidth: CGFloat?
    @State private var toastAlignment = ToastAlignment()
    @State private var toastTop: CGFloat?
    /// An open thread with its action bar where the tab bar was shows the toast over it.
    @State private var toastHost = ThreadToastHost()
    /// How many times each tab was tapped while open (`tabReselections`).
    @State private var reselections: [AppTab: Int] = [:]

    var body: some View {
        TabView(selection: $navigation.tab) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: tab) {
                    content(tab)
                        .toolbarVisibility(.hidden, for: .tabBar)
                } label: {
                    Label {
                        Text(tab.title)
                    } icon: { Image(tab.icon.rawValue) }
                }
            }
        }
        .accessibilityHidden(bar.isBrowsing)
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { bottomInset = $0 }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
        .overlay { veil }
        .overlay { tabBar }
        .accessibilityHidden(showsSidebar)
        // The iPad's and the open Duo's layouts have their own. Not said by the upright Duo's
        // tabs, which may go only after the cover's came.
        .onDisappear { if !usesFloatingSidebar { app.inboxFollowsMailboxes = false } }
        .overlay {
            if showsSidebar {
                FloatingSidebar(list: sidebarList) {
                    withAnimation(.smooth) { showsSidebar = false }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onWindowSizeChange { windowWidth = $0.width }
        .onAppear {
            if navigation.tab == .mailboxes, navigation.mailboxPath.isEmpty { navigation.tab = .inbox }
        }
        .onGeometryChange(for: ToastAlignment.self) { proxy in
            .window(leadingInset: proxy.safeAreaInsets.leading, trailingInset: proxy.safeAreaInsets.trailing)
        } action: { toastAlignment = $0 }
        .modifier(KeepsFolder(isOn: !usesFloatingSidebar, bar: bar, list: $navigation.list))
        // The Inbox lists another inbox, or every account's lists are another Space's: a group
        // left open in the one before goes.
        .onChange(of: app.inboxKey) { _, key in navigation.leaveInboxGroup(for: key) }
        .onChange(of: app.activeSpace) {
            if navigation.listGroup?.key.isEveryAccount == true { navigation.listGroup = nil }
        }
        // A tapped notification's thread opens in the Inbox (`InboxView` pushes it), also
        // when the tap started the app and the tabs are only now on screen.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            if notified != nil {
                navigation.tab = .inbox
                showsSidebar = false
            }
        }
    }

    // MARK: The bar

    /// Over every page, at the height the system's bar floats, the keyboard passing over it.
    private var tabBar: some View {
        // Alone, the tabs are centred on the window (the Duo's cover), as their toast is.
        let alignment = showsSpaces ? ToastAlignment() : toastAlignment
        return ZStack(alignment: .bottom) {
            // Reduce Motion fades it in place.
            if bar.isShown || !reduceMotion {
                PhoneTabBarView(
                    bar: bar, tab: navigation.tab, showsSpaces: showsSpaces, isIconOnly: isIconOnly,
                    choose: choose, compose: compose, folders: folders
                )
                .padding(.horizontal, TabBarGeometry.margin)
                .padding(.leading, alignment.leading)
                .padding(.trailing, alignment.trailing)
                .padding(.bottom, TabBarGeometry.bottomGap)
                // Past the edge, its shadow included.
                .offset(y: bar.isShown || reduceMotion ? 0 : TabBarGeometry.height + 2 * TabBarGeometry.bottomGap)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea(edges: .bottom)
        .allowsHitTesting(bar.isShown)
        .accessibilityHidden(!bar.isShown)
    }

    /// The round button: with Spaces, and with several accounts to go between.
    private var showsSpaces: Bool { (app.hasSpaces || app.accounts.count > 1) && !usesFloatingSidebar }

    /// The page steps back while the folders are up; a tap on it puts them away.
    private var veil: some View {
        Color.black
            .opacity(bar.isBrowsing ? 0.16 : 0)
            .ignoresSafeArea()
            .contentShape(.rect)
            .onTapGesture { bar.fold() }
            .allowsHitTesting(bar.isBrowsing)
            .animation(.smooth(duration: 0.25), value: bar.isBrowsing)
            .accessibilityHidden(true)
    }

    private func compose() { Task { await app.compose() } }

    /// The iPhone's folder button; the upright Duo has the tabs and its sidebar.
    private var folders: FolderActions? {
        guard !usesFloatingSidebar else { return nil }
        return FolderActions(current: navigation.list, open: open, search: { app.isSearching = true }, compose: compose)
    }

    private func open(_ list: ListChoice) {
        app.endSelecting()
        // A page of its own, over the list open now.
        guard list != .calendar else { return app.openCalendar() }
        // The Inbox again: up to its top.
        if list == .inbox, navigation.list == .inbox { reselections[.inbox, default: 0] += 1 }
        navigation.list = list
    }

    private func choose(_ tab: AppTab) {
        if usesFloatingSidebar, tab == .mailboxes {
            withAnimation(.smooth) { showsSidebar = true }
            return
        }
        // The open tab tapped again: back to its first page, or up to the top.
        if navigation.tab == tab { reselections[tab, default: 0] += 1 }
        if usesFloatingSidebar {
            app.showsEveryAccount = false
            navigation.list = .inbox
        } else {
            navigation.tab = tab
        }
    }

    /// Picking any sidebar row (including the current one) dismisses the floating panel.
    private var sidebarList: Binding<ListChoice> {
        Binding {
            navigation.list
        } set: { list in
            app.endSelecting()
            if list == .inbox { app.inboxMergesAccounts = false }
            withAnimation(.smooth) {
                navigation.list = list
                navigation.readerThread = nil
                showsSidebar = false
            }
        }
    }

    private func content(_ tab: AppTab) -> some View {
        Group {
            switch tab {
            case .inbox: InboxView(path: $navigation.inboxPages, reservesHeaderSpace: usesFloatingSidebar)
            case .mailboxes:
                if let key = navigation.mailbox {
                    MailboxListView(
                        key: key, portraitPath: $navigation.mailboxPages, reservesHeaderSpace: usesFloatingSidebar,
                        onPortraitAccountSelected: { navigation.list = .inbox }
                    )
                    .id(key)
                } else if let scheduled = navigation.scheduled {
                    NavigationStack { ScheduledView(list: scheduled) }
                        .id(scheduled)
                } else if navigation.showsTemplates {
                    NavigationStack { TemplatesView() }
                } else {
                    Color.bgList.ignoresSafeArea()
                }
            }
        }
        // MARK: Sending
        // Notices (sending, undo) sit just above the tab bar, which the safe area here does not
        // count: each page keeps that room itself (`clearsTabBar`).
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                // MARK: First sync
                // Where the toast sits, while none is up; an open thread has mail, so not
                // over its bar.
                if app.windowToasts.isEmpty, !toastHost.isShown {
                    FirstSyncNotice(key: app.inboxKey)
                }
                // A thread shows it over its action bar instead (`ThreadToastHost`).
                if !app.windowToasts.isEmpty, !toastHost.isShown {
                    ToastStack()
                        // Centred on the window (the Duo's cover), only here: the toasts over a
                        // thread's or a selection's bar stay centred on that bar.
                        .environment(\.toastAlignment, toastAlignment)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toastTop = $0 }
                }
            }
            .offset(y: -tabBarRoom)
        }
        .animation(.smooth(duration: 0.25), value: app.windowToasts)
        .environment(\.threadToastHost, toastHost)
        .environment(\.inboxZeroToastTop, app.windowToasts.isEmpty || toastHost.isShown ? nil : toastTop)
        .environment(\.phoneTabBar, bar)
        .environment(\.barNamesFolder, !usesFloatingSidebar)
        .environment(\.tabBarRoom, tabBarRoom)
        .foldsSpacesOnTap(bar)
        // Narrower than any iPhone: the Inbox's row and the thread's actions take less room.
        .environment(\.inboxHeaderIsNarrow, isNarrow)
        .environment(\.inboxHeaderTitleLeads, isIconOnly)
        // The iPhone Duo's cover (wider than any iPhone): a bare Inbox zero.
        .environment(\.inboxZeroIsBare, (windowWidth ?? 0) > Self.widestPhone)
        .environment(\.threadActionsAreCompact, isNarrow)
        .environment(\.threadActionsMatchTabBarHeight, usesFloatingSidebar)
        .environment(\.tabReselections, reselections[tab] ?? 0)
        // The iPhone's Inbox is every account's.
        .onAppear {
            if !usesFloatingSidebar { app.inboxMergesAccounts = true }
        }
        // MARK: One choice of account, for the Inbox and Mailboxes.
        .onChange(of: usesFloatingSidebar, initial: true) { app.inboxFollowsMailboxes = !usesFloatingSidebar }
    }

    /// As wide as an iPhone (or not measured yet).
    private var isPhoneWidth: Bool {
        guard let windowWidth else { return true }
        return windowWidth >= FloatingChrome.narrowWidth && windowWidth <= Self.widestPhone
    }

    /// What the bar covers of the pages, over the safe area.
    private var tabBarRoom: CGFloat { TabBarGeometry.room(safeArea: bottomInset) }

    private var isNarrow: Bool {
        (width ?? .infinity) < FloatingChrome.narrowWidth
    }

    /// The tab bar's items lose their names (Figma: Duo/Tab Bar · Compact, a 309 pt Split
    /// View half).
    private var isIconOnly: Bool {
        (width ?? .infinity) < Self.iconOnlyWidth
    }

    private static let iconOnlyWidth: CGFloat = 340
    private static let widestPhone = DuoPosture.widestPhoneWidth
}

/// The folder open, as the bar's button names it: the same one when another account or Space
/// shows, and the inbox when its label is deleted.
private struct KeepsFolder: ViewModifier {
    let isOn: Bool
    let bar: PhoneTabBar
    @Binding var list: ListChoice
    @Environment(AppModel.self) private var app

    /// Whose mail shows: a Space, and one account of it or (nil) all of them.
    private struct Scope: Equatable {
        let space: String
        let account: Account.ID?
    }

    private var scope: Scope { Scope(space: app.activeSpace, account: app.showsEveryAccount ? nil : app.accountID) }

    func body(content: Content) -> some View {
        content
            .onChange(of: scope) {
                guard isOn else { return }
                let followed = app.followed(list)
                if followed != list { list = followed }
            }
            .onChange(of: app.isGone(list)) { _, isGone in
                if isOn, isGone { list = .inbox }
            }
            #if DEBUG
            // `-Mailbox drafts|sent|trash|spam` opens it at launch, `-Folders YES` brings the
            // folders up, for screenshots.
            .task {
                guard isOn else { return }
                let demo: [String: Mailbox] = ["drafts": .drafts, "sent": .sent, "trash": .trash, "spam": .spam]
                if let name = DemoLaunch.string("Mailbox"), let mailbox = demo[name] {
                    list = .listing(app.showsEveryAccount ? .every(mailbox) : ListingKey(account: app.accountID ?? "", mailbox: mailbox))
                }
                if DemoLaunch.bool("Folders") {
                    try? await Task.sleep(for: .seconds(1))
                    bar.browse()
                }
            }
            #endif
    }
}

/// Whether an open thread, or a list's selection bar, shows the tabs' toast over its
/// action bar where the tab bar was (the toast would sit on the bar otherwise).
@Observable
final class ThreadToastHost {
    fileprivate(set) var isShown = false
    /// The thread (or list) showing it, so one left late never takes it from the next one.
    @ObservationIgnored private var owner: AnyHashable?

    func show(by owner: some Hashable) {
        self.owner = AnyHashable(owner)
        if !isShown { isShown = true }
    }

    func leave(by owner: some Hashable) {
        guard self.owner == AnyHashable(owner) else { return }
        self.owner = nil
        isShown = false
    }
}

extension EnvironmentValues {
    /// Where an open thread takes over the tabs' toast (`ThreadToastHost`); nil outside the
    /// tabs.
    @Entry var threadToastHost: ThreadToastHost?
    /// Counts taps on the tab already open: its stack goes back to its first page, or that
    /// page scrolls up to the top, as Apple's apps do.
    @Entry var tabReselections = 0
}
