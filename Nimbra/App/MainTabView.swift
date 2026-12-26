import SwiftUI

/// Inbox and Mailboxes in the system's Liquid Glass tab bar (Snoozed is a mailbox), and Compose beside it, the round
/// glass button iOS gives a bar's trailing tab. Compose opens the composer; it is never a
/// tab of its own.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @Binding var navigation: MailboxNavigation
    /// On the unfolded Duo in portrait, Mailboxes opens as a floating sidebar.
    var usesFloatingSidebar = false
    @State private var showsSidebar = false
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
        TabView(selection: Binding {
            TabChoice.tab(navigation.tab)
        } set: { chosen in
            switch chosen {
            case .tab(let tab):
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
            case .compose:
                Task { await app.compose() }
            }
        }) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: TabChoice.tab(tab)) {
                    content(tab)
                } label: {
                    Label {
                        Text(tab.title)
                    } icon: { Image(tab.icon.rawValue) }
                }
            }
            Tab(value: TabChoice.compose, role: .search) {
                Color.clear
            } label: {
                Label { Text("Compose") } icon: { Image(NimbraIcon.compose.rawValue) }
            }
        }
        // The bar shrinks while a list scrolls down, as Apple's own apps' do.
        .tabBarMinimizeBehavior(.onScrollDown)
        .background {
            if usesFloatingSidebar {
                ComposeTabAction { Task { await app.compose() } }
                    .allowsHitTesting(false)
            }
        }
        .accessibilityHidden(showsSidebar)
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
            if usesFloatingSidebar, navigation.tab == .mailboxes, navigation.mailboxPath.isEmpty {
                navigation.tab = .inbox
            }
        }
        .onGeometryChange(for: ToastAlignment.self) { proxy in
            .window(leadingInset: proxy.safeAreaInsets.leading, trailingInset: proxy.safeAreaInsets.trailing)
        } action: { toastAlignment = $0 }
        // A tapped notification's thread opens in the Inbox (`InboxView` pushes it), also
        // when the tap started the app and the tabs are only now on screen.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            if notified != nil {
                navigation.tab = .inbox
                showsSidebar = false
            }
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
            case .inbox: InboxView(path: $navigation.inboxPath, reservesHeaderSpace: usesFloatingSidebar)
            case .mailboxes:
                if usesFloatingSidebar {
                    if let key = navigation.mailbox {
                        MailboxListView(
                            key: key, portraitPath: $navigation.mailboxThreadPath,
                            onPortraitAccountSelected: { navigation.list = .inbox }
                        )
                        .id(key)
                    } else if let scheduled = navigation.scheduled {
                        NavigationStack { ScheduledView(list: scheduled) }
                            .id(scheduled)
                    } else {
                        Color.bgList.ignoresSafeArea()
                    }
                } else {
                    MailboxesView(path: $navigation.mailboxPath)
                }
            }
        }
        // MARK: Sending
        // Notices (sending, undo) sit just above the tab bar.
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                // MARK: First sync
                // Where the toast sits, while none is up; an open thread has mail, so not
                // over its bar.
                if app.toast == nil, !toastHost.isShown {
                    FirstSyncNotice(key: app.inboxKey)
                }
                // A thread shows it over its action bar instead (`ThreadToastHost`).
                if let toast = app.toast, !toastHost.isShown {
                    ToastView(toast: toast) { action in
                        Task { await app.run(action) }
                    }
                    // Centred on the window (the Duo's cover), only here: the toasts over a
                    // thread's or a selection's bar stay centred on that bar.
                    .environment(\.toastAlignment, toastAlignment)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { toastTop = $0 }
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.smooth(duration: 0.25), value: app.toast)
        .environment(\.threadToastHost, toastHost)
        .environment(\.inboxZeroToastTop, app.toast == nil || toastHost.isShown ? nil : toastTop)
        // Duo/Tab Bar · Compact: the icons alone, on a 309 pt Split View half.
        .tabBarIconsOnly(isIconOnly)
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
    }

    /// As wide as an iPhone (or not measured yet).
    private var isPhoneWidth: Bool {
        guard let windowWidth else { return true }
        return windowWidth >= FloatingChrome.narrowWidth && windowWidth <= Self.widestPhone
    }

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

/// What the tab bar offers: a tab, or Compose.
private enum TabChoice: Hashable {
    case tab(AppTab)
    case compose
}
