import SwiftUI

/// The kit's Toast, floating over the tab bar: an icon, a sentence in Subhead Medium and
/// at most one action, a 44pt target in the accent (Undo). While its action has a time
/// (Undo send), a bar along its foot runs out with it.
struct ToastView: View {
    /// How far iOS floats the Liquid Glass tab bar above the screen's bottom edge. A toast
    /// keeps the same gap above the bar, so it never touches it.
    static let gapAboveBar: CGFloat = 21

    let toast: Toast
    /// Under it: the gap above the tab bar, or none over a bar that sets its own spacing.
    var bottomGap = ToastView.gapAboveBar
    let act: (Toast.Action) -> Void

    var body: some View {
        HStack(spacing: 10) {
            if let progress = toast.progress {
                // An action on many conversations, going out: how much has.
                ProgressRing(progress: progress, size: 18)
            } else {
                Icon(toast.icon, size: 18)
                    .foregroundStyle(toast.icon == .wifiOff ? Color.accentAmber : Color.textSecondary)
            }
            Text(verbatim: toast.text)
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 12)
            // Cancel, quieter than Undo beside it (Figma: Action queue · Toast).
            if let cancel = toast.cancel {
                Button {
                    act(cancel)
                } label: {
                    Text(cancel.title)
                        .nimbraText(.subheadMedium)
                        .fixedSize()
                        .foregroundStyle(Color.textSecondary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
            }
            if let action = toast.action {
                Button {
                    act(action)
                } label: {
                    Text(action.title)
                        .nimbraText(.subheadMedium)
                        .fixedSize()
                        .foregroundStyle(Color.accent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Color.surfaceSelected, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, toast.action == nil && toast.cancel == nil ? 18 : 6)
        .padding(.vertical, 6)
        .frame(minHeight: 56)
        .overlay(alignment: .bottom) {
            if let countdown = toast.countdown {
                CountdownBar(window: countdown)
            }
        }
        .clipShape(.capsule)
        .glassEffect(.regular.tint(Color.surfaceRaised), in: .capsule)
        .overlay(Capsule().strokeBorder(Color.borderSubtle))
        .padding(.horizontal, 20)
        .padding(.bottom, bottomGap)
        .accessibilityElement(children: .contain)
    }
}

/// The time left, as a bar (`progress`: the accent, the text colour in Mono) along the
/// toast's foot that shortens to nothing when the time is up. Its value is the seconds
/// left, for VoiceOver.
private struct CountdownBar: View {
    let window: ClosedRange<Date>

    var body: some View {
        TimelineView(.animation) { context in
            let left = max(0, window.upperBound.timeIntervalSince(context.date))
            let total = max(window.upperBound.timeIntervalSince(window.lowerBound), 0.001)
            GeometryReader { proxy in
                Rectangle()
                    .fill(Color.progress)
                    .frame(width: proxy.size.width * min(1, left / total))
            }
            .frame(height: 3)
            .accessibilityElement()
            .accessibilityLabel(Text("Time to undo"))
            .accessibilityValue(Text("\(Int(left.rounded(.up))) seconds"))
        }
    }
}

private extension Toast.Action {
    var title: LocalizedStringKey {
        switch self {
        case .undoSend, .undo: "Undo"
        case .cancel: "Cancel"
        }
    }
}
