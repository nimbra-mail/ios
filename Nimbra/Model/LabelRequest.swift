import Foundation

/// The Labels sheet for a thread, or for many picked together (15 · Labels): pick its
/// labels, or move it to one.
nonisolated struct LabelRequest: Identifiable, Hashable, Sendable {
    nonisolated enum Mode: Hashable, Sendable {
        /// Labels added and taken off, each with a tap.
        case label
        /// Move to: the label added and, from an inbox, out of it.
        case move
    }

    /// One thread, or a selection (all of one account): never empty.
    let threads: [MailThread.ID]
    let mode: Mode

    init(thread: MailThread.ID, mode: Mode) {
        self.threads = [thread]
        self.mode = mode
    }

    /// A selection's threads, all of one account.
    init?(threads: [MailThread.ID], mode: Mode) {
        guard !threads.isEmpty else { return nil }
        self.threads = threads
        self.mode = mode
    }

    /// The thread, or the selection's first (its account is all of theirs).
    var thread: MailThread.ID { threads[0] }
    /// A selection: a label goes on every one of them as one job.
    var isMany: Bool { threads.count > 1 }

    var id: Self { self }
}
