import Foundation

/// What the snooze sheet keeps for next time, as the Mac keeps it: the time last picked and
/// "Only if nobody replies". Kept on this device (`@AppStorage`).
nonisolated enum SnoozeDefaults {
    /// The time last picked, in minutes after midnight.
    static let timeKey = "Snooze.Time"
    /// 9:00 AM until a time is picked, as on the Mac.
    static let timeByDefault = 9 * 60
    /// "Only if nobody replies" (a reminder).
    static let onlyIfNoReplyKey = "Snooze.OnlyIfNoReply"
    static let onlyIfNoReplyByDefault = false
}
