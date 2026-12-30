import SwiftUI

/// The spinner under a list's last row, which brings the next page as it comes into sight.
/// It has to be a child of the list's own `LazyVStack`: in a plain stack it would appear with
/// the list, however far down it is, and load one page only.
struct MorePages: View {
    let key: ListingKey
    @Environment(AppModel.self) private var app

    var body: some View {
        if let listing = app.listings[key], let next = listing.nextPage {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                // Again when a page leaves it in sight (a filter hides most rows), and once
                // the connection is back.
                .task(id: Turn(page: next, rows: listing.threads.count, isOffline: app.isOffline)) {
                    // A page that just came in pushes this out of sight, which ends the task:
                    // the one after it is only for whoever scrolls on.
                    try? await Task.sleep(for: .milliseconds(100))
                    guard await app.isReadyForMore(key) else { return }
                    // On its own: the page it brings ends this task, not what follows it.
                    Task { await app.loadMoreListing(key) }
                }
        }
    }

    private struct Turn: Hashable {
        let page: String
        /// A list of every account's messages has the same `page` until its last.
        let rows: Int
        let isOffline: Bool
    }
}
