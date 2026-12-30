/// The conversations of the list an open one came from, in the order the list shows them, to
/// go to the one above or below. It keeps those that have left the list since: reading the
/// first of the unread ones takes it off that list, and Previous still goes back to it.
nonisolated struct ReadingOrder: Equatable, Sendable {
    private(set) var ids: [MailThread.ID] = []

    /// Takes in what the list shows now: new mail above what was there, a next page below.
    mutating func update(with listed: [MailThread.ID]) {
        let known = Set(ids)
        let above = listed.prefix { !known.contains($0) }
        guard above.count < listed.count else {
            // Nothing in common: a list just opened.
            if !listed.isEmpty { ids = listed }
            return
        }
        ids = above + ids + listed.dropFirst(above.count).filter { !known.contains($0) }
    }

    /// The nearest ones above and below `id` that are still there.
    func neighbours(of id: MailThread.ID, isThere: (MailThread.ID) -> Bool) -> (previous: MailThread.ID?, next: MailThread.ID?) {
        guard let index = ids.firstIndex(of: id) else { return (nil, nil) }
        return (ids[..<index].last(where: isThere), ids[(index + 1)...].first(where: isThere))
    }

    /// How many are below `id`.
    func remaining(after id: MailThread.ID) -> Int {
        ids.firstIndex(of: id).map { ids.count - 1 - $0 } ?? 0
    }
}
