import SwiftUI

// MARK: A list beside its thread (iPad, iPhone Duo)

extension EnvironmentValues {
    /// In a list beside the thread (iPad, Duo): the thread shown there, which its row
    /// highlights (`ThreadRow`). Nil in a list that pushes its threads (the iPhone's).
    @Entry var selectedThread: MailThread.ID?? = nil
}

extension Binding where Value == [MailThread.ID] {
    /// A navigation path that never pushes: a row's `NavigationLink(value:)` picks its
    /// thread instead, for the thread column beside the list to show.
    static func selecting(_ selection: Binding<MailThread.ID?>) -> Binding<[MailThread.ID]> {
        Binding(
            get: { [] },
            set: { path in
                if let id = path.last { selection.wrappedValue = id }
            }
        )
    }
}

/// The inbox's list as 02 · Inbox draws it, for a column beside the thread: the split
/// inbox's chips (when the sidebar does not list the categories), the threads under TODAY
/// and EARLIER, more as it scrolls, pull to refresh, and Inbox zero behind it when it is
/// empty. No bar of its own: the column puts its own over it. Rows pick their thread inside
/// a `NavigationStack(path: .selecting(…))`.
struct InboxList: View {
    /// The split inbox's chips above the threads; off when the sidebar lists the categories.
    var showsChips = true
    /// Inbox zero behind the empty list; off when the layout draws it behind every column.
    var showsInboxZero = true
    /// A tapped row opens its thread over the list (an iPhone Duo's Mailboxes side);
    /// otherwise rows only select.
    var opensThreads = false
    @Environment(AppModel.self) private var app
    /// No chips over a bare Inbox zero (`inboxZeroIsBare`).
    @Environment(\.inboxZeroIsBare) private var zeroIsBare

    var body: some View {
        let threads = app.inboxThreads
        let shown = app.inboxFilter.apply(threads)
        let listing = app.inboxListing
        let chips = showsChips && app.hasSplitInbox(app.accountID) && !(zeroIsBare && app.isWholeInboxZero)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if chips {
                    SplitChips()
                        .padding(.top, 12)
                        .padding(.bottom, 16)
                }
                if !threads.isEmpty {
                    Color.clear.frame(height: chips ? 0 : 16)
                    if shown.isEmpty {
                        Text("No unread mail")
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                    ThreadSections(threads: shown)
                        // The rows' highlight sits 8 pt in from the column's edges.
                        .padding(.horizontal, 8)
                        .environment(\.listInset, 8)
                    if listing?.nextPage != nil {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 24)
                            .task { await app.loadMoreInbox() }
                    }
                } else if listing?.isFresh != true {
                    // Rows' shapes while the first page comes, then the rows over them.
                    LoadingRows()
                        .padding(.horizontal, 8)
                        .padding(.top, chips ? 0 : 8)
                        .transition(.opacity)
                }
            }
        }
        .animation(.smooth(duration: 0.3), value: threads.isEmpty)
        .refreshable {
            if let key = app.inboxKey { await app.refresh(key) }
        }
        .scrollEdgeEffectStyle(.soft, for: .top)
        .background {
            if threads.isEmpty, listing?.isFresh == true {
                if showsInboxZero { InboxZeroView() }
            } else {
                Color.bgList.ignoresSafeArea()
            }
        }
        // Rows pick their thread (`Binding.selecting`) and nothing is pushed, unless they
        // open it.
        .navigationDestination(for: MailThread.ID.self) { id in
            if opensThreads { ThreadView(id: id) } else { Color.bgList }
        }
    }
}
