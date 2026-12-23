import Foundation

/// What the app keeps about notifications on this device, in its own defaults (no mail in
/// it: account ids and the engine's opaque cursors).
///
/// The per-account switches are the engine's (`Engine.muteAccount`). An account whose switch
/// is off still has its changes checked, so turning it back on does not bring a backlog of
/// banners.
nonisolated final class NotificationStore: @unchecked Sendable {
    // UserDefaults is thread-safe; it is the only state.
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private enum Key {
        static let muted = "Notifications.MutedAccounts"
        static let asked = "Notifications.Asked"
        static let scheduled = "Notifications.ScheduledReturns"
        static let waiting = "Notifications.WaitingForPush"
        static let buttons = "Notifications.Buttons"
        static let soundName = "Notifications.SoundName"
        static let heldTold = "Notifications.HeldSendsTold"
        static let heldNotified = "Notifications.HeldSendsNotified"
        static func cursor(_ account: Account.ID) -> String { "Notifications.Cursor.\(account)" }
    }

    /// The accounts whose switch was off while the switches were kept here, before the engine
    /// kept them; nil once they were handed over (`AppModel.moveMutedAccounts`).
    var mutedBeforeEngine: Set<Account.ID>? {
        get { defaults.stringArray(forKey: Key.muted).map(Set.init) }
        set { defaults.set(newValue?.sorted(), forKey: Key.muted) }
    }

    /// 16 · Ask was shown once (turned on or "Not now"): it does not come back by itself.
    var asked: Bool {
        get { defaults.bool(forKey: Key.asked) }
        set { defaults.set(newValue, forKey: Key.asked) }
    }

    /// The snooze returns scheduled as exact notifications (their ids), until `wake_due`
    /// brings the thread back: those are not shown a second time.
    var scheduledReturns: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.scheduled) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.scheduled) }
    }

    /// New threads held back for the push to show (`PushOwnership`): ids and times only.
    var waitingForPush: [WaitingNote] {
        get { defaults.data(forKey: Key.waiting).flatMap { try? JSONDecoder().decode([WaitingNote].self, from: $0) } ?? [] }
        set { defaults.set(newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue), forKey: Key.waiting) }
    }

    /// The Send later messages held back that the person was told of in the app, and those a
    /// notification was shown for (`AppModel+HeldSends`): ids and times, nothing of the messages.
    var toldHeldSends: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.heldTold) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.heldTold) }
    }

    var notifiedHeldSends: Set<String> {
        get { Set(defaults.stringArray(forKey: Key.heldNotified) ?? []) }
        set { defaults.set(newValue.sorted(), forKey: Key.heldNotified) }
    }

    /// The buttons new-mail notifications show (Settings › Notifications), Done and Mark as
    /// read until chosen. Kept here: the engine's `Preferences` do not carry them.
    var buttons: [NotificationButton] {
        get { defaults.stringArray(forKey: Key.buttons).map(NotificationButton.saved) ?? NotificationButton.standard }
        set { defaults.set(newValue.map(\.rawValue), forKey: Key.buttons) }
    }

    /// The notification sound chosen in Settings, by file (`NotificationSoundOption`);
    /// Nimbra's chime until one is chosen.
    var soundName: String {
        get { defaults.string(forKey: Key.soundName) ?? NotificationSoundOption.nimbraChime.rawValue }
        set { defaults.set(newValue, forKey: Key.soundName) }
    }

    /// Where `check_for_changes` reads from next for an account.
    func cursor(_ account: Account.ID) -> String? {
        defaults.string(forKey: Key.cursor(account))
    }

    func setCursor(_ cursor: String?, for account: Account.ID) {
        defaults.set(cursor, forKey: Key.cursor(account))
    }

    /// An account removed from the device or turned off: nothing of it stays. Turned on
    /// again, it is checked from then on, as a new one.
    func forget(_ account: Account.ID) {
        setCursor(nil, for: account)
        waitingForPush.removeAll { $0.account == account }
    }
}
