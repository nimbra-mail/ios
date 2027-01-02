import SwiftUI

/// A conversation opened over a list, and from it the ones above and below: the arrows of its
/// top bar, and the next one after Done when Settings say so (`AfterHandling`). They take its
/// place in the same page, so Back always goes to the list.
struct ThreadReader: View {
    /// Where the conversations around it come from.
    enum Source: Equatable {
        case list(ListChoice)
        case search
    }

    let id: MailThread.ID
    /// Nil where they are not gone through: one waiting in Gatekeeper is answered.
    let source: Source?
    /// Shows another one where the layout holds the one open (a column beside the list); nil
    /// where the page keeps it itself.
    var select: ((MailThread.ID) -> Void)?
    @Environment(AppModel.self) private var app
    /// The one gone to from `id`.
    @State private var steppedTo: MailThread.ID?
    @State private var arrival: ThreadSteps.Direction?
    @State private var order = ReadingOrder()

    private var shown: MailThread.ID { steppedTo ?? id }

    var body: some View {
        let shown = shown
        let around = order.neighbours(of: shown) { app.thread($0) != nil }
        ThreadView(id: shown)
            .id(shown)
            .environment(\.threadArrival, arrival)
            .environment(\.threadSteps, ThreadSteps(
                previous: around.previous, next: around.next, following: following(shown, next: around.next)
            ) { go(from: shown, to: $0, $1) })
            // The tab bar slides away as the thread opens; its action bar takes the bar's place.
            .slidesTabBarAway()
            .onChange(of: listed, initial: true) { _, listed in order.update(with: listed) }
            .onChange(of: id) { steppedTo = nil }
            // Opened again on its first one: what an earlier page went on to is not on screen.
            .onAppear {
                if let steppedTo {
                    app.steppedThread = (from: id, to: steppedTo)
                } else if app.steppedThread?.from == id {
                    app.steppedThread = nil
                }
            }
            // Near the end of what is listed: the page after it, so Next goes on.
            .task(id: shown) { await loadMore() }
    }

    private var listed: [MailThread.ID] {
        switch source {
        case .list(let list): app.readingOrder(in: list, current: shown)
        // Search draws its results from the bottom up, the newest nearest the field.
        case .search: app.searchResults.reversed().map(\.id)
        case nil: []
        }
    }

    private func following(_ shown: MailThread.ID, next: MailThread.ID?) -> MailThread.ID? {
        guard case .list(let list) = source else { return next }
        return app.nextAfterHandling(shown, in: list, next: next)
    }

    private func go(from: MailThread.ID, to: MailThread.ID, _ direction: ThreadSteps.Direction) {
        // Asked twice (the thread leaving its list, and the action's end): once is enough.
        guard from == shown else { return }
        if let select { return select(to) }
        arrival = direction
        steppedTo = to
        app.steppedThread = (from: id, to: to)
    }

    private func loadMore() async {
        guard case .list(let list) = source, let key = app.listingKey(list), app.openGroup?.key != key,
              order.remaining(after: shown) < 3, app.listings[key]?.nextPage != nil,
              await isReadyForMore(key) else { return }
        // On its own: going to another thread ends this task, not the page's download.
        Task { await app.loadMoreListing(key) }
    }

    /// Waits for what would make `loadMoreListing` give up: a page on its way, and in a list
    /// of every account, one being fetched again. False once another thread is shown.
    private func isReadyForMore(_ key: ListingKey) async -> Bool {
        while let listing = app.listings[key], listing.isLoadingMore || (key.isEveryAccount && listing.isRefreshing) {
            try? await Task.sleep(for: .milliseconds(150))
            if Task.isCancelled { return false }
        }
        return !Task.isCancelled
    }
}

extension AppModel {
    /// The threads of `list` from top to bottom, as its page sets them out: starred first
    /// when the Inbox is, Snoozed by when they come back. A sender group's row opens a page of
    /// its own, so it is stepped over; in that page, the threads are the group's.
    func readingOrder(in list: ListChoice, current: MailThread.ID? = nil) -> [MailThread.ID] {
        guard let key = listingKey(list) else { return [] }
        if let ref = openGroup, ref.key == key {
            return members(of: ref.sender, in: key, previous: groupRows[ref] ?? []).map(\.id)
        }
        let entries = entries(in: key, threads: threads(in: list))
        let groups = Set(entries.lazy.filter { $0.threads.count > 1 }.map(\.id))
        let rows: [MailThread]
        if list == .inbox {
            let starredFirst = deviceDefaults.string(forKey: InboxType.key) == InboxType.starredFirst.rawValue
            let layout = inboxLayout(
                entries.map(\.thread), starredFirst: starredFirst, keeping: Set([current].compactMap(\.self))
            )
            rows = (layout.starred ?? []) + layout.groups.flatMap(\.threads)
        } else {
            rows = MailboxListView.groups(entries.map(\.thread), in: key, app: self).flatMap(\.threads)
        }
        return rows.map(\.id).filter { !groups.contains($0) }
    }
}
