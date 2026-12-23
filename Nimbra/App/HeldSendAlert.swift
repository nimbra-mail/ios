import SwiftUI

extension View {
    /// Tells of a Send later message that was due and cannot be protected as it asks: which,
    /// why, and Open (when its draft can be read here).
    func tellsHeldSends() -> some View {
        modifier(HeldSendAlert())
    }
}

/// Up only while the app is in front: its subject may be one that was to be encrypted, so it
/// is not in what the app switcher keeps of the screen.
private struct HeldSendAlert: ViewModifier {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        let held = scenePhase == .active ? app.heldSendShown : nil
        content.alert(title(held), isPresented: shows(held), presenting: held) { held in
            if held.problem != nil {
                Button("Open") { Task { await app.openHeldSend(held) } }
                Button("Not now", role: .cancel) { app.leaveHeldSend(held) }
            } else {
                Button("OK", role: .cancel) { app.leaveHeldSend(held) }
            }
        } message: { held in
            Text(verbatim: held.why + " " + AppModel.whereNow(inDrafts: true))
        }
    }

    private func title(_ held: HeldSend?) -> Text {
        guard let held else { return Text(verbatim: "") }
        return Text("\(AppModel.quoted(held.subject)) was not sent.")
    }

    /// The buttons say what becomes of it; leaving the front only takes it off the screen.
    private func shows(_ held: HeldSend?) -> Binding<Bool> {
        Binding(get: { held != nil }, set: { _ in })
    }
}
