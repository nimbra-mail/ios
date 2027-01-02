import Foundation
import NimbraCore

/// Selecting threads in a list to act on together, as the Mac picks them: started from a
/// row's menu or the list's More, rows picked and unpicked, Select all (the rest of the
/// mailbox loading as it goes, up to `selectAllMost`), Shift to extend, Cancel. What is
/// done to them is `AppModel+BulkActions`.
extension AppModel {
    /// Select all stops here, as on the Mac (`SELECT_ALL_MOST`).
    static let selectAllMost = 2000

    /// Selecting in the list `key`.
    func isSelecting(in key: ListingKey?) -> Bool {
        guard let key else { return false }
        return selection?.key == key
    }

    /// The threads a list shows, in its order: the Inbox's as its filter lets through.
    func selectableThreads(in key: ListingKey) -> [MailThread] {
        if let sender = selection?.sender, selection?.key == key {
            return members(of: sender, in: key, previous: groupRows[SenderGroupRef(key: key, sender: sender)] ?? [])
        }
        // A group's row is not picked, nor what is in it.
        let listed: [MailThread] = entries(in: key, threads: shownThreads(in: key)).compactMap { entry in
            if case .thread(let thread) = entry { thread } else { nil }
        }
        // Nor what the Starred section leaves to Show all.
        let isFlat = selection?.key == key && selection?.isFlat == true
        return key == inboxKey && !isFlat ? listedInInbox(listed, keeping: Set([openInList].compactMap(\.self))) : listed
    }

    /// What is picked and still listed, in the list's order.
    var selectedThreads: [MailThread] {
        guard let selection, !selection.ids.isEmpty else { return [] }
        return selectableThreads(in: selection.key).filter { selection.ids.contains($0.id) }
    }

    func isSelected(_ id: MailThread.ID) -> Bool {
        selection?.ids.contains(id) == true
    }

    /// Every thread the list shows is picked.
    var isAllSelected: Bool {
        guard let selection else { return false }
        let threads = selectableThreads(in: selection.key)
        return !threads.isEmpty && threads.allSatisfy { selection.ids.contains($0.id) }
    }

    /// Starts selecting in `key`, with `id` picked (a row's Select).
    func beginSelecting(in key: ListingKey, with id: MailThread.ID? = nil, sender: String? = nil, flat: Bool = false) {
        selection = ThreadSelection(key: key, ids: id.map { [$0] } ?? [], anchor: id, sender: sender, isFlat: flat)
    }

    /// Cancel, Escape, or an action taken: nothing is picked any more.
    func endSelecting() {
        selection = nil
    }

    /// A row tapped while selecting: picked, or unpicked.
    func toggleSelected(_ id: MailThread.ID) {
        guard var selection else { return }
        if selection.ids.remove(id) == nil { selection.ids.insert(id) }
        selection.anchor = id
        self.selection = selection
    }

    /// Shift-click: every row from the last one picked to `id` is picked (just `id` when
    /// there is none to extend from). The anchor stays, as in a Mac list.
    func extendSelection(to id: MailThread.ID) {
        guard var selection else { return }
        let ids = selectableThreads(in: selection.key).map(\.id)
        guard let anchor = selection.anchor, let from = ids.firstIndex(of: anchor), let to = ids.firstIndex(of: id) else {
            toggleSelected(id)
            return
        }
        selection.ids.formUnion(ids[min(from, to)...max(from, to)])
        self.selection = selection
    }

    func deselectAll() {
        selection?.ids = []
        selection?.anchor = nil
    }

    /// Every thread the list shows, and the rest of the mailbox as its pages load, up to
    /// `selectAllMost`. Stops when the selection changes meanwhile (another list, a row
    /// unpicked, Cancel). Network.
    func selectAll() async {
        guard let key = selection?.key else { return }
        var picked = pickAll(in: key)
        if let sender = selection?.sender {
            let ref = SenderGroupRef(key: key, sender: sender)
            while picked < Self.selectAllMost, hasOlderMail(ref) {
                // A page already on its way is waited for: asking meanwhile does nothing.
                while selection?.key == key, groupSearches[ref]?.isLoading == true {
                    do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
                }
                guard selection?.key == key, selection?.ids.count == picked else { return }
                wakeOlderMail(ref)
                let asked = groupSearches[ref]?.ask.map(\.next)
                await loadOlderMail(ref)
                guard selection?.key == key, selection?.ids.count == picked else { return }
                picked = pickAll(in: key)
                // No page further than before (offline, or it failed): stop.
                if groupSearches[ref]?.ask.map(\.next) == asked { break }
            }
        } else {
            var asked = Set([listings[key]?.nextPage].compactMap(\.self))
            while picked < Self.selectAllMost, listings[key]?.nextPage != nil {
                let loaded = listings[key]?.threads.count ?? 0
                // Those in groups, or that the Unread filter hides, are not picked, but they
                // count: else all of the mailbox loads.
                if loaded >= Self.selectAllMost { break }
                await loadMoreListing(key)
                // Changed meanwhile: what the person did since wins.
                guard selection?.key == key, selection?.ids.count == picked else { return }
                picked = pickAll(in: key)
                // No mail and no new page (offline, or it failed): stop rather than ask again.
                // A page may add no row to pick, all of it in groups.
                let isNewPage = listings[key]?.nextPage.map { asked.insert($0).inserted } ?? false
                if listings[key]?.threads.count ?? 0 <= loaded, !isNewPage { break }
            }
        }
        if picked >= Self.selectAllMost {
            show(Toast(icon: .check, text: String(localized: "Selected the first \(Self.selectAllMost).")))
        }
    }

    /// Picks what the list shows now (at most `selectAllMost`); how many are picked.
    @discardableResult
    private func pickAll(in key: ListingKey) -> Int {
        let ids = selectableThreads(in: key).prefix(Self.selectAllMost).map(\.id)
        selection?.ids = Set(ids)
        return selection?.ids.count ?? 0
    }

    /// What the bar offers for what is picked, by the list's mailbox.
    var bulkOptions: BulkOptions? {
        guard let selection else { return nil }
        return BulkOptions(mailbox: selection.key.mailbox, threads: selectedThreads) { [weak self] id in
            self?.account(id)?.kind.hasLabels
        }
    }

    /// Acts on what is picked, ending the selection first (the rows leave or change at
    /// once; the toast follows how it goes). Nothing picked, nothing done.
    func actOnSelection(_ action: BulkAction) async {
        guard selection != nil else { return }
        let ids = selectedThreads.map(\.id)
        endSelecting()
        guard !ids.isEmpty else { return }
        await runBulk(action, on: ids)
    }
}
