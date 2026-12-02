import SwiftUI

/// The kit's iPad/Search Field at the top of the sidebar: it opens Search.
struct SidebarSearchField: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Icon(.search, size: 18)
                Text("Search mail")
                    .nimbraText(.body)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Color.textTertiary)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background(Color.surfaceHover, in: .capsule)
            .overlay(Capsule().strokeBorder(Color.borderSubtle))
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Search mail"))
        .accessibilityAddTraits(.isSearchField)
    }
}
