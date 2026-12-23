import Foundation

/// Where the inbox was left: the account shown, its split inbox category and whether All
/// inboxes was picked, kept across launches as the Mac opens where it was. Not secret (an
/// account id, a category and a choice), so in the app's defaults. A notification's thread
/// opens over it; search is never kept.
nonisolated struct PlaceStore: @unchecked Sendable {
    // UserDefaults is thread-safe; nil keeps nothing (the sample mail, previews).
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }

    /// Keeps nothing: for the sample mail, so a demo never moves the real place.
    static let nowhere = PlaceStore(defaults: nil)

    nonisolated struct Place: Equatable, Sendable {
        var account: Account.ID
        var split: SplitCategory?
        /// All inboxes was picked (Mailboxes, the sidebar).
        var allInboxes = false
    }

    private enum Key {
        static let account = "Place.Account"
        static let split = "Place.Split"
        static let allInboxes = "Place.AllInboxes"
    }

    var place: Place? {
        get {
            guard let account = defaults?.string(forKey: Key.account) else { return nil }
            let split = defaults?.string(forKey: Key.split).flatMap(SplitCategory.init(saved:))
            let allInboxes = defaults?.bool(forKey: Key.allInboxes) ?? false
            return Place(account: account, split: split, allInboxes: allInboxes)
        }
        nonmutating set {
            defaults?.set(newValue?.account, forKey: Key.account)
            defaults?.set(newValue?.split?.saved, forKey: Key.split)
            defaults?.set(newValue?.allInboxes, forKey: Key.allInboxes)
        }
    }
}

extension AppModel {
    /// Keeps the account, category and All inboxes shown, once the launch has put back the
    /// last ones.
    func keepPlace() {
        guard isPlaceRestored else { return }
        placeStore.place = accountID.map { PlaceStore.Place(account: $0, split: split, allInboxes: showsEveryAccount) }
    }

    /// The account kept from the last run, before the accounts are listed: shown when it is
    /// still on this device (`reloadAccounts` keeps it), else the default.
    func restoreAccount() -> PlaceStore.Place? {
        let place = placeStore.place
        if let place, !isPlaceRestored { accountID = place.account }
        return place
    }

    /// Its category, once the account's mailboxes say whether it still has it (another style
    /// of categories may have been chosen since: the whole inbox then), and All inboxes while
    /// there is more than one account to show.
    func restoreSplit(_ place: PlaceStore.Place?) {
        if let place, place.account == accountID { split = place.split.flatMap { splits(place.account).contains($0) ? $0 : nil } }
        if let place, place.allInboxes, spaceAccounts.count > 1 { showsEveryAccount = true }
        isPlaceRestored = true
        keepPlace()
    }
}
