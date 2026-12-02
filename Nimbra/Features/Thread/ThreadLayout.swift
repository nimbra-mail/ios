import SwiftUI

/// How the thread (03 · Thread) sits in its space: the iPhone's full width with its own bar
/// of actions at the bottom, or a column beside the list (iPad, Duo), whose actions are in
/// its top bar and whose text keeps to a readable width.
nonisolated struct ThreadLayout: Equatable, Sendable {
    /// Space on either side of the text.
    var margin: CGFloat = 20
    /// The text's widest, centred in the column; nil fills it.
    var maxWidth: CGFloat?
    /// Space above the labels.
    var top: CGFloat = 8
    /// The bar of actions at the bottom (the iPhone's); a column puts them in its top bar.
    var hasActionBar = true
    /// Folded messages together in one rounded card, each with the sender over the start of
    /// its text (the iPad's 02 · Inbox); the iPhone's are lines across the page.
    var foldsInCard = false

    static let phone = ThreadLayout()
}

extension EnvironmentValues {
    @Entry var threadLayout = ThreadLayout.phone
}
