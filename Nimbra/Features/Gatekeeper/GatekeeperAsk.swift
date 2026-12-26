import SwiftUI

/// The question above a mail opened from Gatekeeper: accept what its sender writes, or block
/// them. Opening the mail answers nothing.
struct GatekeeperAsk: View {
    let name: String
    let answer: (_ accept: Bool) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("\(name) is writing to you for the first time. Accept their mail?")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 4)
            let buttons = dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            buttons {
                button(Text("Block"), color: .accentRose, fill: .accentRose.opacity(0.14)) { answer(false) }
                button(Text("Accept"), color: .onAccent, fill: .accent) { answer(true) }
            }
        }
        .padding(14)
        .background(Color.surfaceSelected, in: .rect(cornerRadius: 22))
        .accessibilityElement(children: .contain)
    }

    private func button(_ title: Text, color: Color, fill: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            title
                .nimbraText(.sender)
                .foregroundStyle(color)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(fill, in: .capsule)
                // The tint is over the list's own background, not the block's violet.
                .background(Color.bgList, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }
}
