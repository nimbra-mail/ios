import SwiftUI

/// The signed-in app, laid out for the window's width (`AppLayout`): the tabs on an iPhone,
/// the list and the thread on an iPhone Duo's open screens, and the sidebar, list and thread
/// on an iPad.
struct AdaptiveRoot: View {
    @Environment(AppModel.self) private var app
    @State private var width: CGFloat?

    var body: some View {
        Group {
            if let width {
                switch AppLayout(width: width) {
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
        // The whole window's width, safe areas included.
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing
        } action: { width = $0 }
    }
}
