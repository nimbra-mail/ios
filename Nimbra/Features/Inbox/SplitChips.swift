import SwiftUI

/// The split inbox's chips, running past the screen's edge: Inbox (all of it) first, then
/// Gmail's categories, each with its unread count (02 · Inbox).
struct SplitChips: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil)
                ForEach(SplitCategory.allCases) { category in
                    chip(category)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }

    /// A category's chip, or (nil) the whole Inbox's.
    private func chip(_ category: SplitCategory?) -> some View {
        let isSelected = category == app.split
        let unread = app.unreadCount(category)
        return Button {
            Task { await app.selectSplit(category) }
        } label: {
            ChipLabel(title: Text(category?.title ?? "Inbox"), count: unread, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
