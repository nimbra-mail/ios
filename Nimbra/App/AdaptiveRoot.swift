import SwiftUI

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
        // The Duo can put its status indicators beside the content, leaving no top inset.
        // The Duo's tab and navigation stacks can lay their bars at the window's top
        // despite added safe-area padding. Reserve real layout space for the missing inset.
        .padding(.top, max(0, FloatingChrome.margin - (window?.topInset ?? FloatingChrome.margin)))
        .background(Color.bgList.ignoresSafeArea())
        .onGeometryChange(for: Window.self) { proxy in
            Window(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                topInset: proxy.safeAreaInsets.top
            )
        } action: { window = $0 }
    }

    private nonisolated struct Window: Equatable, Sendable {
        let width: CGFloat
        let topInset: CGFloat
    }
}
