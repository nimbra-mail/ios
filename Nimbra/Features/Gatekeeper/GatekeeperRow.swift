import SwiftUI

/// A mail that waits: who wrote it and when, its subject and first words, then Block and
/// Accept, for someone known at a glance.
struct GatekeeperRow: View {
    let thread: MailThread
    let answer: (_ accept: Bool) -> Void
    @Environment(\.selectedThread) private var selectedThread
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let name = thread.shownSender(drafts: false)
        HStack(spacing: 0) {
            ThreadLink(id: thread.id) { mail(name) }
                .buttonStyle(.plain)
            // Apart, so that a finger between them answers nothing.
            HStack(spacing: 8) {
                GatekeeperButton(icon: .ban, tint: .accentRose, name: name, answer: String(localized: "Block")) { answer(false) }
                GatekeeperButton(icon: .check, tint: .accent, name: name, answer: String(localized: "Accept")) { answer(true) }
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 16).fill(Color.surfaceSelected).padding(.horizontal, 8)
            }
        }
    }

    /// Its mail is open beside the list.
    private var isSelected: Bool { selectedThread != nil && selectedThread == thread.id }

    private func mail(_ name: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            if let sender = thread.sender {
                SenderAvatar(person: sender, authenticity: thread.authenticity)
            }
            VStack(alignment: .leading, spacing: 2) {
                // At the largest text sizes the time goes under the name, which needs the line.
                let line = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                    : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 7))
                line {
                    Text(verbatim: name)
                        .nimbraText(.sender)
                        .foregroundStyle(Color.textPrimary)
                    Text(verbatim: MailDate.short(thread.date))
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize()
                }
                Text(verbatim: thread.shownSubject)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: thread.snippet)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// One of a row's two answers: a 36 pt tinted circle, 44 pt to the finger.
private struct GatekeeperButton: View {
    let icon: NimbraIcon
    let tint: Color
    /// Whose mail it answers: read with the answer, as every row has the same two.
    let name: String
    let answer: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Icon(icon, size: 17)
                // The circle keeps its size: so does what is in it.
                .dynamicTypeSize(...DynamicTypeSize.large)
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(tint.opacity(0.12), in: .circle)
                .frame(width: 44, height: 48)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(answer), \(name)"))
    }
}
