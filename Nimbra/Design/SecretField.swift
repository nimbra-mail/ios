import SwiftUI

/// A password or API token field whose eye shows it as plain text without the row jumping.
/// A `SecureField` and a `TextField` are not the same height, and swapping one for the
/// other drops the focus (and the keyboard with it). So both stay laid out on top of each
/// other, only the one in use is seen, and the focus moves across when the eye is tapped.
struct SecretField<Focus: Hashable>: View {
    let label: LocalizedStringKey
    @Binding var text: String
    /// Shown as plain text.
    let revealed: Bool
    /// A password the system can fill in and save; an API token is not one.
    let isPassword: Bool
    let focus: FocusState<Focus?>.Binding
    /// The focus of the hidden field (the dots) and of the shown one (the text).
    let hidden: Focus
    let shown: Focus
    /// What the empty field says.
    var prompt: LocalizedStringKey = "Required"

    var body: some View {
        ZStack(alignment: .leading) {
            SecureField(label, text: $text, prompt: Text.fieldPrompt(prompt))
                .textContentType(isPassword ? .password : nil)
                .focused(focus, equals: hidden)
                .seen(!revealed)
            TextField(label, text: $text, prompt: Text.fieldPrompt(prompt))
                .focused(focus, equals: shown)
                .seen(revealed)
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .onChange(of: revealed) { _, revealed in
            let from = revealed ? hidden : shown
            if focus.wrappedValue == from { focus.wrappedValue = revealed ? shown : hidden }
        }
    }
}

/// For a form with one secret field: which of its two fields has the focus.
enum SecretFocus: Hashable {
    case hidden, shown
}

private extension View {
    /// The field in use: the other one keeps its place but is neither seen, touched nor read.
    func seen(_ seen: Bool) -> some View {
        opacity(seen ? 1 : 0)
            .allowsHitTesting(seen)
            .accessibilityHidden(!seen)
    }
}
