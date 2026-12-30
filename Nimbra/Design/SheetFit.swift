import SwiftUI

extension View {
    /// A sheet as tall as what it shows (`height`), with nothing empty under it. Taller than
    /// the kit draws one (15 · Labels, 538 pt), it starts there and pulls up to the whole
    /// screen.
    func sheetFits(_ height: CGFloat) -> some View {
        let tallest: CGFloat = 538
        return presentationDetents(height <= tallest ? [.height(height)] : [.height(tallest), .large])
    }
}
