import SwiftUI

/// A Footnote under a grouped list: what its rows do, in text/tertiary.
struct GroupFootnote: View {
    let text: Text
    /// A warning's is amber.
    var color: Color = .textTertiary

    init(_ text: LocalizedStringKey) { self.text = Text(text) }
    init(_ text: Text, color: Color = .textTertiary) {
        self.text = text
        self.color = color
    }

    var body: some View {
        text
            .nimbraText(.footnote)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 6)
    }
}
