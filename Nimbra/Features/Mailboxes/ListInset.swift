import SwiftUI

extension EnvironmentValues {
    /// Space between a column's edges and its rows (8 pt in the iPad's list column, as the
    /// Inbox's); none on the iPhone, whose rows run edge to edge.
    @Entry var listInset: CGFloat = 0
}
