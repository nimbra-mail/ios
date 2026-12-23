import SwiftUI

extension View {
    /// Covers a screen where a passphrase is typed, or a secret key is taken in or handed out,
    /// while the app is not in front: iOS's picture of it for the app switcher shows none of it.
    func coveredInSwitcher() -> some View { modifier(SwitcherCover()) }
}

private struct SwitcherCover: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.overlay {
            if scenePhase != .active {
                Color.surfaceRaised
                    .ignoresSafeArea()
                    .overlay { Icon(.lock, size: 26).foregroundStyle(Color.textFaint) }
                    .accessibilityHidden(true)
                    // At once: iOS takes its picture as the app leaves.
                    .transition(.identity)
            }
        }
    }
}
