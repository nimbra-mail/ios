import SwiftUI

/// 08 · Settings · Lists and swipes · Starred sender list: the senders whose new mail gets a
/// star. Swiped away, one is taken off the list, with Undo; its stars stay.
struct StarredSendersView: View {
    @Environment(AppModel.self) private var app
    /// The row swiped open, by address.
    @State private var openRow: String?

    var body: some View {
        let senders = app.starredSenders
        SettingsScreen(title: Text("Starred senders")) {
            GroupCard {
                if senders.isEmpty {
                    note(
                        Text("No one yet"), color: .textSecondary,
                        Text("To add someone, touch and hold one of their emails and star its sender.")
                    )
                } else {
                    ForEach(Array(senders.enumerated()), id: \.element.address) { index, sender in
                        ListRow(Text(verbatim: sender.address), icon: .user, divider: index > 0)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            // Opaque over the button as it slides: the card's own fill on the sheet's.
                            .background(Color.surfaceHover)
                            .background(Color.surfaceRaised)
                            .swipeRow(
                                id: sender.address,
                                openRow: $openRow,
                                trailing: [
                                    SwipeAction(id: "remove", icon: .trash, title: "Remove", role: .destructive) {
                                        Task { await app.removeStarredSender(sender.address) }
                                    },
                                ],
                                fullSwipeTrailing: true
                            )
                    }
                }
            }
            GroupFootnote("New mail from the people you pick gets a star.")
        }
        .task { await app.loadPreferences() }
    }

    /// A card's two lines: what is so, and what to do about it.
    private func note(_ title: Text, color: Color, _ detail: Text) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            title
                .nimbraText(.body)
                .foregroundStyle(color)
            detail
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}

#Preview {
    NavigationStack { StarredSendersView() }
        .environment(AppModel.sample())
}
