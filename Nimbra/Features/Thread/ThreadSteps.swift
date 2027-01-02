import SwiftUI

/// The conversations above and below the one open, in the list it came from.
struct ThreadSteps {
    enum Direction { case previous, next }

    let previous: MailThread.ID?
    let next: MailThread.ID?
    /// What opens once the thread is handled.
    let following: MailThread.ID?
    let go: (MailThread.ID, Direction) -> Void
}

extension EnvironmentValues {
    /// Where an open thread's arrows go (`ThreadReader`).
    @Entry var threadSteps: ThreadSteps?
    /// Which way the thread shown was reached from another; nil when it was opened from a list.
    @Entry var threadArrival: ThreadSteps.Direction?
}
