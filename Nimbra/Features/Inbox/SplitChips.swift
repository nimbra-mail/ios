import SwiftUI

/// The split inbox's chips, running past the screen's edge: Inbox (all of it) first, then
/// the categories the inbox is divided in, each with its unread count (02 · Inbox).
struct SplitChips: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(nil)
                ForEach(app.inboxSplits) { category in
                    chip(category)
                }
            }
            .padding(.horizontal, 20)
        }
        .scrollIndicators(.hidden)
    }

    /// A category's chip, or (nil) the whole Inbox's.
    private func chip(_ category: SplitCategory?) -> some View {
        let isSelected = category == app.shownSplit
        let unread = app.unreadCount(category)
        let title = category.map { app.title(of: $0) } ?? "Inbox"
        return Button {
            Task { await app.selectSplit(category) }
        } label: {
            ChipLabel(title: Text(title), count: unread, isSelected: isSelected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
