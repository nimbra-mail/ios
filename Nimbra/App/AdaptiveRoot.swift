import SwiftUI
import UIKit

/// The signed-in app, laid out for the window's width (`AppLayout`): the tabs on an iPhone,
/// the list and the thread on an iPhone Duo's open screens, and the sidebar, list and thread
/// on an iPad.
struct AdaptiveRoot: View {
    @Environment(AppModel.self) private var app
    @State private var window: Window?
    /// Search's toasts, shown over a thread opened from it (the tabs' host is under the sheet).
    @State private var searchToasts = ThreadToastHost()
    @State private var navigation = MailboxNavigation(tab: DemoLaunch.string("Tab") == "mailboxes" ? .mailboxes : .inbox)

    var body: some View {
        @Bindable var app = app
        Group {
            if let window {
                switch AppLayout(width: window.width) {
                case .compact: MainTabView(navigation: $navigation)
                // The list and the thread side by side, the tabs under them.
                case .duo: DuoSplitView(navigation: $navigation)
                case .regular: RegularSplitView(list: $navigation.list)
                }
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        // Search is an app-wide action, even with an empty inbox or when the layout changes.
        // Its own toast host: a thread opened from it shows the toast (Undo send) over its
        // action bar, as one opened in the tabs does (`ThreadToastHost`).
        .sheet(isPresented: $app.isSearching) {
            SearchView()
                .environment(\.threadToastHost, searchToasts)
                .environment(\.threadActionsAreCompact, (window?.width ?? .infinity) < FloatingChrome.narrowWidth)
        }
        .environment(\.usesDuoSideReaderToolbar, window.map {
            DuoPosture.usesVerticalReaderToolbar(
                window: CGSize(width: $0.width, height: $0.height), sideInset: $0.sideInset,
                isPhone: UIDevice.current.userInterfaceIdiom == .phone
            )
        } ?? false)
        // The Duo can put its status indicators beside the content, leaving no top inset.
        // The Duo's tab and navigation stacks can lay their bars at the window's top
        // despite added safe-area padding. Reserve real layout space for the missing inset.
        .padding(.top, max(0, FloatingChrome.margin - (window?.topInset ?? FloatingChrome.margin)))
        .background(Color.bgList.ignoresSafeArea())
        .onGeometryChange(for: Window.self) { proxy in
            Window(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
                sideInset: max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing),
                topInset: proxy.safeAreaInsets.top
            )
        } action: { measured in
            // On the first regular-width layout, restore the account scope as before.
            if window == nil, AppLayout(width: measured.width) == .regular, app.showsEveryAccount {
                navigation.list = .listing(.allInboxes)
            }
            window = measured
        }
    }

    private nonisolated struct Window: Equatable, Sendable {
        let width: CGFloat
        let height: CGFloat
        let sideInset: CGFloat
        let topInset: CGFloat
    }
}
