import Foundation

/// The new-mail notifications a push already showed, by `acct:` id, with when: the
/// extension writes it (one at a time, under its lock), and the app reads it so its own
/// check does not show the same mail again. Kept 48 hours, in the App Group's defaults.
/// No mail in it: account and thread ids only.
nonisolated final class NotificationLedger: @unchecked Sendable {
    // UserDefaults is thread-safe; it is the only state.
    private let defaults: UserDefaults
    private static let key = "Push.Ledger"
    /// How long an entry is kept.
    static let keep: TimeInterval = 48 * 3600
    /// A push's notification covers a row this much older than it, too: a message's own
    /// time is the sender's or the server's clock, not the iPhone's.
    static let slack: TimeInterval = 5 * 60

    init(defaults: UserDefaults = AppGroup.defaults) {
        self.defaults = defaults
    }

    private var entries: [String: Double] {
        get { defaults.dictionary(forKey: Self.key) as? [String: Double] ?? [:] }
        set { defaults.set(newValue, forKey: Self.key) }
    }

    /// When a push last showed this id, if within the last 48 hours.
    func shown(_ id: String) -> Date? {
        entries[id].map(Date.init(timeIntervalSince1970:))
    }

    /// A push showed `id` at `date`; entries older than 48 hours go.
    func record(_ id: String, at date: Date) {
        var kept = entries.filter { date.timeIntervalSince1970 - $0.value < Self.keep }
        kept[id] = date.timeIntervalSince1970
        entries = kept
    }

    /// Whether a push showed `id` for mail of `time` (or newer): a notification of an
    /// older message in the same thread does not count.
    func covers(_ id: String, mailAt time: Date) -> Bool {
        guard let shown = shown(id) else { return false }
        return shown >= time.addingTimeInterval(-Self.slack)
    }
}
