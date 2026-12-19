import SwiftUI

/// Inbox and Mailboxes in the system's Liquid Glass tab bar (Snoozed is a mailbox), and Compose beside it, the round
/// glass button iOS gives a bar's trailing tab. Compose opens the composer; it is never a
/// tab of its own.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @State private var choice = TabChoice.tab(MainTabView.tabAtLaunch)
    /// The width inside the safe area: narrower than an iPhone in an iPhone Duo's Split View.
    @State private var width: CGFloat?
    /// The whole window's, safe areas included: wider than any iPhone on the Duo's cover.
    @State private var windowWidth: CGFloat?
    /// An open thread with its action bar where the tab bar was shows the toast over it.
    @State private var toastHost = ThreadToastHost()
    /// How many times each tab was tapped while open (`tabReselections`).
    @State private var reselections: [AppTab: Int] = [:]

    var body: some View {
        TabView(selection: Binding {
            choice
        } set: { chosen in
            // The open tab tapped again: back to its first page, or up to the top.
            if chosen == choice, case .tab(let tab) = chosen { reselections[tab, default: 0] += 1 }
            choice = chosen
        }) {
            ForEach(AppTab.allCases) { tab in
                Tab(value: TabChoice.tab(tab)) {
                    content(tab)
                } label: {
                    Label { Text(tab.title) } icon: { Image(tab.icon.rawValue) }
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
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .onWindowSizeChange { windowWidth = $0.width }
        // A tapped notification's thread opens in the Inbox (`InboxView` pushes it), also
        // when the tap started the app and the tabs are only now on screen.
        .onChange(of: app.notifiedThread, initial: true) { _, notified in
            if notified != nil { choice = .tab(.inbox) }
        }
        // Choosing Compose opens the composer and leaves the tab as it was.
        .onChange(of: choice) { previous, chosen in
            guard chosen == .compose else { return }
            choice = previous
            Task { await app.compose() }
        }
    }

    private func content(_ tab: AppTab) -> some View {
        Group {
            switch tab {
            case .inbox: InboxView()
            case .mailboxes: MailboxesView()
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
                    .id(toast.id)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .animation(.smooth(duration: 0.25), value: app.toast)
        .environment(\.threadToastHost, toastHost)
        // Duo/Tab Bar · Compact: the icons alone, on a 309 pt Split View half.
        .tabBarIconsOnly(isIconOnly)
        // Narrower than any iPhone: the Inbox's row and the thread's actions take less room.
        .environment(\.inboxHeaderIsNarrow, isNarrow)
        .environment(\.inboxHeaderTitleLeads, isIconOnly)
        // The iPhone Duo's cover (wider than any iPhone): a bare Inbox zero.
        .environment(\.inboxZeroIsBare, (windowWidth ?? 0) > Self.widestPhone)
        .environment(\.threadActionsAreCompact, isNarrow)
        .environment(\.tabReselections, reselections[tab] ?? 0)
        // The iPhone's Inbox is every account's.
        .onAppear { app.inboxMergesAccounts = true }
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

extension MainTabView {
    /// Debug builds open a tab at launch, for screenshots: `-Tab mailboxes`.
    private static var tabAtLaunch: AppTab {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "Tab") {
        case "mailboxes": return .mailboxes
        default: return .inbox
        }
        #else
        return .inbox
        #endif
    }
}
