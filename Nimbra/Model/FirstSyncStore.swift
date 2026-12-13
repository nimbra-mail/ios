import Foundation

/// The accounts whose inbox this device has listed once (`AppModel+FirstSync`): an account
/// not in it, with nothing kept yet, is loading for the first time. Not secret (an account
/// id), so in the app's defaults, one key per account, removed with the account.
nonisolated struct FirstSyncStore: @unchecked Sendable {
    // UserDefaults is thread-safe; nil keeps nothing (the sample mail, previews).
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }

    /// Keeps nothing: for the sample mail, so a demo never marks a real account.
    static let nowhere = FirstSyncStore(defaults: nil)

    func hasLoaded(_ account: Account.ID) -> Bool {
        defaults?.bool(forKey: Self.key(account)) ?? false
    }

    func markLoaded(_ account: Account.ID) {
        defaults?.set(true, forKey: Self.key(account))
    }

    func forget(_ account: Account.ID) {
        defaults?.removeObject(forKey: Self.key(account))
    }

    static func key(_ account: Account.ID) -> String {
        "loadedOnce.\(account)"
    }
}
