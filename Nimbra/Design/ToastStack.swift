import SwiftUI

/// The window's toasts (`AppModel.windowToasts`), newest on top: a message still in its undo
/// time keeps its own under whatever is said after it.
struct ToastStack: View {
    /// Under the lowest one, as `ToastView.bottomGap`.
    var bottomGap = ToastView.gapAboveBar
    var maxWidth: CGFloat? = nil

    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(spacing: 8) {
            ForEach(app.windowToasts) { toast in
                ToastView(toast: toast, bottomGap: 0, maxWidth: maxWidth) { action in
                    Task { await app.run(action) }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.bottom, bottomGap)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
