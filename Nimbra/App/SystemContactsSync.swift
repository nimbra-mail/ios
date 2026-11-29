import SwiftUI

extension View {
    /// Keeps the engine's copy of Apple Contacts current while the app is in front
    /// (`AppModel.keepSystemContactsCurrent`), at a low priority. Never asks for access.
    func keepsSystemContactsCurrent() -> some View {
        modifier(SystemContactsSync())
    }
}

private struct SystemContactsSync: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        // Starts over when the app comes back to the front, once the launch has listed the
        // accounts, and when they change (they mark the user's own card).
        content.task(id: Watch(isActive: scenePhase == .active, phase: app.phase, addresses: app.accounts.map(\.email)), priority: .utility) {
            guard scenePhase == .active else { return }
            await app.keepSystemContactsCurrent()
        }
    }

    private struct Watch: Equatable {
        let isActive: Bool
        let phase: AppModel.Phase
        let addresses: [String]
    }
}
