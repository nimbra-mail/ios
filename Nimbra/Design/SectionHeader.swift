import SwiftUI

/// The kit's Section Header: an overline above a grouped list.
struct SectionHeader: View {
    let title: LocalizedStringKey
    /// Faint on a plain background; the iPad sidebar's glass needs `textTertiary` to read
    /// over the aurora behind it.
    var color = Color.textFaint

    init(_ title: LocalizedStringKey, color: Color = .textFaint) {
        self.title = title
        self.color = color
    }

    var body: some View {
        Text(title)
            .nimbraText(.overline)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 4)
            .padding(.top, 10)
            .accessibilityAddTraits(.isHeader)
    }
}
