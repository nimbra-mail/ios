import SwiftUI
import UIKit

/// The signed-in app, laid out for the window's width (`AppLayout`): the tabs on an iPhone,
/// the list and the thread on an iPhone Duo's open screens, and the sidebar, list and thread
/// on an iPad.
struct AdaptiveRoot: View {
    @Environment(AppModel.self) private var app
    @State private var window: Window?

    var body: some View {
        Group {
            if let window {
                switch AppLayout(width: window.width) {
                case .compact: MainTabView()
                // The list and the thread side by side, the tabs under them.
                case .duo: DuoSplitView()
                // All inboxes, if it was picked (Mailboxes, or the sidebar last run).
                case .regular: RegularSplitView(list: app.showsEveryAccount ? .listing(.allInboxes) : .inbox)
                }
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        .environment(\.usesDuoSideReaderToolbar, window.map {
            DuoPosture.usesVerticalReaderToolbar(
                window: CGSize(width: $0.width, height: $0.height), sideInset: $0.sideInset,
                isPhone: UIDevice.current.userInterfaceIdiom == .phone
            )
        } ?? false)
        // The Duo can put its status indicators beside the content, leaving no top inset.
        // Keep the glass clear of that edge without adding space under an ordinary status
        // bar; as safe area, so skies and the mail's page still reach the edge.
        .safeAreaPadding(.top, max(0, FloatingChrome.margin - (window?.topInset ?? FloatingChrome.margin)))
        .onGeometryChange(for: Window.self) { proxy in
            Window(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom,
                sideInset: max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing),
                topInset: proxy.safeAreaInsets.top
            )
        } action: { window = $0 }
    }

    private nonisolated struct Window: Equatable, Sendable {
        let width: CGFloat
        let height: CGFloat
        let sideInset: CGFloat
        let topInset: CGFloat
    }
}
