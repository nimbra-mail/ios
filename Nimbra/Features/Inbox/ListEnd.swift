import SwiftUI

/// The foot of a list with more to load: the next page comes while it is on screen, one
/// after another as long as they bring rows. A page whose conversations all go into groups
/// brings none: the one after it waits for a scroll (`wakesListEnd`). Without groups one that
/// brings none is mail the Unread filter hides: the list goes on past it, though not through
/// the whole mailbox (`selectAllMost`).
struct ListEnd: View {
    let key: ListingKey
    /// The rows above it.
    let rows: Int
    let load: () async -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.listScrolls) private var scrolls
    @State private var isVisible = false

    /// What a page is asked for at: once each.
    private struct Place: Hashable {
        let key: ListingKey
        let rows: Int
        let scrolls: Int
        /// How far the list has loaded, hidden mail too; nil when only rows count.
        let loaded: Int?
        let page: String?
        /// Once the connection is back, it asks again.
        let isOffline: Bool
    }

    @State private var asked: Place?

    /// Where the next page is due; nil out of sight, or with one on its way.
    private var due: Place? {
        guard isVisible, let listing = app.listings[key], !listing.isLoadingMore, !listing.isRefreshing else { return nil }
        let goesOn = !app.preferences.groupBySender && listing.threads.count < AppModel.selectAllMost
        return Place(
            key: key, rows: rows, scrolls: scrolls,
            loaded: goesOn ? listing.threads.count : nil, page: goesOn ? listing.nextPage : nil,
            isOffline: app.isOffline
        )
    }

    /// Nothing is on its way until the next scroll.
    private var isResting: Bool { due.map { $0 == asked } ?? false }

    var body: some View {
        ProgressView()
            .opacity(isResting ? 0 : 1)
            .accessibilityHidden(isResting)
            .frame(maxWidth: .infinity)
            .onScrollVisibilityChange(threshold: 0.1) { visible in
                isVisible = visible
                if !visible { asked = nil }
            }
            // A view of its own for each place: `task(id:)` here misses a change when `due`
            // changes twice in a frame, and then the same place later is no change to it.
            .background {
                if let due {
                    Color.clear
                        .task { await ask(at: due) }
                        .id(due)
                }
            }
    }

    private func ask(at due: Place) async {
        guard due != asked else { return }
        // The rows a page brought push this out of sight first.
        try? await Task.sleep(for: .milliseconds(100))
        guard !Task.isCancelled else { return }
        asked = due
        // Its own task: `due` goes as soon as the page is on its way.
        Task { await load() }
    }
}

extension View {
    /// On the list's scroll view: a scroll at its end asks for one more page (`ListEnd`).
    func wakesListEnd() -> some View {
        modifier(ListEndWaking())
    }
}

private struct ListEndWaking: ViewModifier {
    @State private var scrolls = 0

    func body(content: Content) -> some View {
        content
            .environment(\.listScrolls, scrolls)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting || phase == .animating { scrolls += 1 }
            }
    }
}

extension EnvironmentValues {
    /// How many times the list was scrolled.
    @Entry var listScrolls = 0
}
