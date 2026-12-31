import NimbraCore
import SwiftUI

/// Yes, Maybe and No to an invitation, the one given in the accent. For a meeting that
/// repeats it asks first which times are meant, unless its email says (`times`).
struct EventAnswers: View {
    @Environment(AppModel.self) private var app
    let event: CalendarEvent
    var times: EventTimes?
    var height: CGFloat = 44
    /// In the bar, whose glass is the ground.
    var isOnGlass = false
    @State private var asked: EventAnswer?

    var body: some View {
        HStack(spacing: 4) {
            button(.yes, "Yes")
            button(.maybe, "Maybe")
            button(.no, "No")
        }
        .padding(isOnGlass ? 0 : 4)
        .background { if !isOnGlass { Capsule().fill(Color.surfaceHover) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Your answer"))
        .confirmationDialog("Your answer", isPresented: isAsking, titleVisibility: .visible, presenting: asked) { answer in
            Button("Every time") { app.answer(event, answer, times: .all) }
            Button("This time only") { app.answer(event, answer, times: .this) }
            Button("Cancel", role: .cancel) {}
        }
        .sensoryFeedback(.selection, trigger: event.answer)
    }

    private var isAsking: Binding<Bool> {
        Binding { asked != nil } set: { if !$0 { asked = nil } }
    }

    private func button(_ answer: EventAnswer, _ title: LocalizedStringKey) -> some View {
        let isGiven = event.answer == answer
        return Button {
            guard !isGiven else { return }
            if let times { app.answer(event, answer, times: times) }
            else if event.series == nil { app.answer(event, answer) }
            else { asked = answer }
        } label: {
            Text(title)
                .nimbraText(.subheadMedium)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(isGiven ? Color.onAccent : Color.textPrimary)
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, minHeight: height)
                .background { if isGiven { Capsule().fill(Color.accent) } }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isGiven ? .isSelected : [])
    }
}
