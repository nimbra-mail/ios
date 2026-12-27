import SwiftUI

/// Searches a list of templates as it is typed; its button empties it and lets it go.
struct TemplateSearchField: View {
    @Binding var query: String
    let isFocused: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 10) {
            Icon(.search)
                .foregroundStyle(Color.textTertiary)
            TextField(text: $query, prompt: Text("Search templates").foregroundStyle(Color.textTertiary)) { Text("Search templates") }
                .nimbraText(.body)
                .foregroundStyle(Color.textPrimary)
                .tint(Color.accent)
                .focused(isFocused)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if isFocused.wrappedValue || !query.isEmpty {
                Button {
                    query = ""
                    isFocused.wrappedValue = false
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
        .frame(minHeight: 44)
        .background(Color.surfaceHover, in: .capsule)
        .contentShape(.capsule)
        .onTapGesture { isFocused.wrappedValue = true }
        .padding(.horizontal, 16)
    }
}
