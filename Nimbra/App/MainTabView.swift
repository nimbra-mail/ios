import SwiftUI

/// The three tabs in the system's Liquid Glass tab bar, and Compose beside it, the round
/// glass button iOS gives a bar's trailing tab. Compose opens the composer; it is never a
/// tab of its own.
struct MainTabView: View {
    @Environment(AppModel.self) private var app
    @State private var choice = TabChoice.tab(MainTabView.tabAtLaunch)

    var body: some View {
        TabView(selection: $choice) {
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
            case .snoozed: SnoozedView()
            case .mailboxes: MailboxesView()
            }
        }
        // MARK: Sending
        // Notices (sending, undo) sit just above the tab bar.
        .safeAreaInset(edge: .bottom) {
            if let toast = app.toast {
                ToastView(toast: toast) { action in
                    Task { await app.run(action) }
                }
                .id(toast.id)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.smooth(duration: 0.25), value: app.toast)
    }
}

/// What the tab bar offers: a tab, or Compose.
private enum TabChoice: Hashable {
    case tab(AppTab)
    case compose
}

extension MainTabView {
    /// Debug builds open a tab at launch, for screenshots: `-Tab mailboxes|snoozed`.
    private static var tabAtLaunch: AppTab {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "Tab") {
        case "mailboxes": return .mailboxes
        case "snoozed": return .snoozed
        default: return .inbox
        }
        #else
        return .inbox
        #endif
    }
}
