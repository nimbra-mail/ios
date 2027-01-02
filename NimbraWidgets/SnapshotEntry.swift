import WidgetKit

/// A widget at one time.
nonisolated struct SnapshotEntry: TimelineEntry {
    let date: Date
    /// Nothing until the app has listed some mail.
    let snapshot: WidgetSnapshot?
    /// The conversation just done, while Undo is offered.
    var undo: WidgetSnapshot.Held?
    /// The Space it is set to; nil for every account.
    var space: WidgetSnapshot.Space?
    /// The Spaces its mail is laid out by; none to go by account.
    var places: [WidgetSnapshot.Account] = []
    var isTogether = false

    /// What the app wrote last, from now on, worked out at once: iOS goes from one entry to the
    /// next by itself, and only counts drawing it all again.
    static func timeline(space: String?, order: WidgetOrder, followsSun: Bool, now: Date = .now, calendar: Calendar = .current) -> [SnapshotEntry] {
        guard let kept = WidgetSnapshot.load(from: KeychainItems(service: WidgetSnapshot.service)) else {
            return [SnapshotEntry(date: now, snapshot: nil)]
        }
        let shown = kept.shown.of(space: space)
        let set = kept.spaces.first { $0.id == space }
        func entry(_ date: Date, undo: WidgetSnapshot.Held? = nil) -> SnapshotEntry {
            SnapshotEntry(
                date: date, snapshot: shown, undo: undo, space: set,
                places: order == .spaces && set == nil ? shown.places : [], isTogether: order == .together
            )
        }
        if followsSun {
            // The sun moves on, until midnight.
            let midnight = calendar.startOfDay(for: now.addingTimeInterval(24 * 3600))
            return stride(from: now, to: max(midnight, now.addingTimeInterval(1)), by: 20 * 60).map { entry($0) }
        }
        // Undo is where the conversation was.
        guard let held = kept.held, shown.accounts.contains(where: { $0.id == held.id.account }) else { return [entry(now)] }
        let ends = held.since.addingTimeInterval(WidgetSnapshot.Held.undoLasts)
        return ends > now ? [entry(now, undo: held), entry(ends)] : [entry(now)]
    }
}
