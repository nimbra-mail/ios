import SwiftUI

/// The signed-in app, laid out for the window's width (`AppLayout`): the tabs on an iPhone,
/// the list and the thread on an iPhone Duo's open screens, and the sidebar, list and thread
/// on an iPad.
struct AdaptiveRoot: View {
    @State private var width: CGFloat?

    var body: some View {
        Group {
            if let width {
                switch AppLayout(width: width) {
                case .compact: MainTabView()
                // The list and the thread side by side, the tabs under them.
                case .duo: DuoSplitView()
                case .regular: RegularSplitView()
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
