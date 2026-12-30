import SwiftUI

/// Search's field, at the bottom where the thumb is: what to look for, everywhere or in the
/// one shelf that is open. Its clear button empties it and keeps the keyboard up, to type again.
struct SearchField: View {
    @Binding var text: String
    let prompt: Text
    /// The shelf the field looks in, before what is typed.
    var place: LocalizedStringResource?
    /// The servers are being asked.
    var isBusy = false
    let isFocused: FocusState<Bool>.Binding
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Icon(.search)
                    .foregroundStyle(Color.textSecondary)
                    .opacity(isBusy ? 0 : 1)
                if isBusy { ProgressView().controlSize(.small) }
            }
            if let place {
                Text(place)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.surfaceSelected, in: .capsule)
                    .accessibilityHidden(true)
            }
            TextField(text: $text, prompt: prompt.foregroundStyle(Color.textTertiary)) { prompt }
                .nimbraText(.body)
                .foregroundStyle(Color.textPrimary)
                .tint(Color.accent)
                .focused(isFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(submit)
            if !text.isEmpty {
                Button {
                    text = ""
                    isFocused.wrappedValue = true
                } label: {
                    Icon(.x, size: 18)
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear"))
                .padding(.trailing, -12)
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(Color.surfaceHover, in: .capsule)
        .overlay(Capsule().strokeBorder(isFocused.wrappedValue ? Color.accent.opacity(0.5) : Color.borderSubtle))
        .contentShape(.capsule)
        .onTapGesture { isFocused.wrappedValue = true }
        .animation(.smooth, value: isFocused.wrappedValue)
    }
}
