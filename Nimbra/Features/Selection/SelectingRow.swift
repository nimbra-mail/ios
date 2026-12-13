import SwiftUI
import UIKit

extension EnvironmentValues {
    /// While threads are being selected, whether this row's is: its check shows, filled when
    /// picked (`ThreadRow`). Nil when not selecting.
    @Entry var rowCheck: Bool?
}

/// A thread's row while selecting: a tap picks or unpicks it, Shift-click (an iPad's
/// pointer and keyboard) picks every row from the last one picked; nothing opens and the
/// row does not swipe. VoiceOver hears it as a button that is selected or not.
struct SelectingRow<Label: View>: View {
    let id: MailThread.ID
    @ViewBuilder let label: Label
    @Environment(AppModel.self) private var app

    var body: some View {
        let isOn = app.isSelected(id)
        label
            .environment(\.rowCheck, isOn)
            .contentShape(.rect)
            .gesture(SelectionTap { extends in
                withAnimation(.snappy(duration: 0.2)) {
                    if extends { app.extendSelection(to: id) } else { app.toggleSelected(id) }
                }
            })
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { app.toggleSelected(id) }
    }
}

/// A tap that says whether Shift was held (a hardware keyboard's, with a pointer or a
/// touch): SwiftUI's own tap does not.
private struct SelectionTap: UIGestureRecognizerRepresentable {
    let tapped: (_ extends: Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        guard recognizer.state == .ended else { return }
        tapped(recognizer.modifierFlags.contains(.shift))
    }
}
