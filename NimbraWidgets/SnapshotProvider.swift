import WidgetKit

/// The entries of a widget, with what is chosen on it: the app has it drawn again when what it
/// shows changes.
struct SnapshotProvider<Options: WidgetOptions>: AppIntentTimelineProvider {
    var followsSun = false

    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: .now, snapshot: .madeUp)
    }

    /// The gallery shows made-up mail: looking at it never has iOS keep a picture of the user's.
    func snapshot(for options: Options, in context: Context) async -> SnapshotEntry {
        if context.isPreview { return placeholder(in: context) }
        return SnapshotEntry.timeline(space: options.space?.id, order: options.order, followsSun: false)[0]
    }

    func timeline(for options: Options, in context: Context) async -> Timeline<SnapshotEntry> {
        Timeline(
            entries: SnapshotEntry.timeline(space: options.space?.id, order: options.order, followsSun: followsSun),
            policy: followsSun ? .atEnd : .never
        )
    }
}
