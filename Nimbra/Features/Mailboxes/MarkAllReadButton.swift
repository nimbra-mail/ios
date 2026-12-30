import NimbraCore
import SwiftUI

/// Mark all as read, in a list's More menu while it has unread mail: an inbox category's
/// names the category, as only its mail is marked.
struct MarkAllReadButton: View {
    @Environment(AppModel.self) private var app
    let key: ListingKey

    var body: some View {
        if app.hasUnread(in: key) {
            Button {
                Task { await app.markAllRead(in: key) }
            } label: {
                if let category = SplitCategory(key.mailbox) {
                    Text("Mark \(String(localized: category.title)) as read")
                } else {
                    Text("Mark all as read")
                }
            }
        }
    }
}
