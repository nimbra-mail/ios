import SwiftUI

/// Beside the list's first heading, what to read next: only the unread mail of the box shown,
/// then, once it is all read, the next box with some.
struct UnreadLine: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let unread = app.unreadCount(app.shownSplit)
        Group {
            if app.inboxFilter == .unread {
                button("Show all") { app.inboxFilter = .all }
            } else if unread > 0 {
                button("See \(unread) unread") { app.inboxFilter = .unread }
            } else {
                NextCategoryButton()
            }
        }
        .padding(.trailing, 20)
    }

    private func button(_ title: LocalizedStringResource, action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.smooth(duration: 0.25), action)
        } label: {
            Text(title).inboxLineLabel()
        }
        .buttonStyle(.plain)
    }
}

/// Opens the first other box with unread mail; nothing when there is none.
struct NextCategoryButton: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        if let next = app.nextUnreadSplit {
            Button {
                Task { await app.selectSplit(next) }
            } label: {
                Text("Next: \(String(localized: next.title)) \(app.unreadCount(next))").inboxLineLabel()
            }
            .buttonStyle(.plain)
        }
    }
}

private extension Text {
    /// Level with a heading, and tall enough for a finger.
    func inboxLineLabel() -> some View {
        nimbraText(.footnote)
            .foregroundStyle(Color.accent)
            .frame(minHeight: 28)
            .contentShape(Rectangle().inset(by: -8))
    }
}
