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
    var maxWidth: CGFloat? = nil
    let act: (Toast.Action) -> Void

    @Environment(\.toastAlignment) private var alignment
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let shape = dynamicTypeSize.isAccessibilitySize
            ? AnyShape(RoundedRectangle(cornerRadius: 28))
            : AnyShape(Capsule())
        content
            .padding(.leading, 18)
            .padding(.trailing, toast.action == nil && toast.cancel == nil ? 18 : 6)
            .padding(.vertical, 6)
            .frame(minHeight: 56)
            .overlay(alignment: .bottom) {
                if let countdown = toast.countdown {
                    CountdownBar(window: countdown)
                }
            }
            .clipShape(shape)
            .glassEffect(.regular.tint(Color.surfaceRaised), in: shape)
            .overlay {
                if dynamicTypeSize.isAccessibilitySize {
                    RoundedRectangle(cornerRadius: 28).strokeBorder(Color.borderSubtle)
                } else {
                    Capsule().strokeBorder(Color.borderSubtle)
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, bottomGap)
            .accessibilityElement(children: .contain)
            .frame(maxWidth: maxWidth)
            .padding(.leading, alignment.leading)
            .padding(.trailing, alignment.trailing)
    }

    @ViewBuilder
    private var content: some View {
        if dynamicTypeSize.isAccessibilitySize {
            ViewThatFits(in: .horizontal) {
                row.fixedSize(horizontal: true, vertical: false)
                VStack(spacing: 8) {
                    HStack(spacing: 10) { icon; message }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { actions }
                            .fixedSize(horizontal: true, vertical: false)
                        VStack(spacing: 4) { actions }
                    }
                }
                .padding(.trailing, 12)
                .padding(.vertical, 6)
            }
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 10) {
            icon
            message
                .padding(.vertical, 12)
            actions
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let progress = toast.progress {
            // An action on many conversations, going out: how much has.
            ProgressRing(progress: progress, size: 18)
        } else {
            Icon(toast.icon, size: 18)
                .foregroundStyle(toast.icon == .wifiOff ? Color.accentAmber : Color.textSecondary)
        }
    }

    private var message: some View {
        Text(verbatim: toast.text)
            .nimbraText(.subheadMedium)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(dynamicTypeSize.isAccessibilitySize ? .center : .leading)
    }

    @ViewBuilder
    private var actions: some View {
        // Stop, quieter than Undo beside it (Figma: Action queue · Toast).
        if let cancel = toast.cancel {
            Button {
                act(cancel)
            } label: {
                Text(toast.title(of: cancel))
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
                Text(toast.title(of: action))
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

extension Toast {
    /// The words on `action`'s button. While an action on many conversations runs, Undo
    /// stands beside Stop and has words of its own: several languages say "Cancel" and
    /// "Undo" with one word.
    func title(of action: Action) -> LocalizedStringResource {
        switch action {
        case .undo where progress != nil:
            LocalizedStringResource("toast-undo-all", defaultValue: "Undo", comment: "The notice of an action on many conversations while it runs: stops it and reverses all it did. Beside “toast-stop”, so the two must read differently.")
        case .undoSend, .undo: "Undo"
        case .open: "Open"
        case .cancel:
            LocalizedStringResource("toast-stop", defaultValue: "Stop", comment: "The notice of an action on many conversations while it runs: stops what has not gone out yet. Beside “toast-undo-all”, so the two must read differently.")
        }
    }
}
