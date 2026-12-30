import Foundation
import NimbraCore

/// What the engine says of the Spaces, read in one go.
nonisolated struct SpaceState: Sendable {
    var spaces: [NimbraCore.Space]
    var active: String
    var accounts: [String]
    var defaultAccount: String?

    /// Memory only.
    init(engine: any MailEngine) {
        spaces = engine.spaces()
        active = engine.activeSpace()
        accounts = engine.spaceAccounts()
        defaultAccount = engine.spaceDefaultAccount()
    }
}

/// A Space's name as the sheet lets it be typed: one line, as long as the engine keeps.
/// The engine counts `spaceNameChars()` in Unicode scalars (Rust's `chars`), so the name is
/// cut at the last whole character (grapheme) that fits: an emoji made of several scalars
/// is never split, here or by the engine.
nonisolated enum SpaceName {
    static let longest = Int(NimbraCore.spaceNameChars())

    static func fitting(_ typed: String) -> String {
        var kept = ""
        var scalars = 0
        for character in typed where !character.isNewline {
            let count = character.unicodeScalars.count
            if scalars + count > longest { break }
            kept.append(character)
            scalars += count
        }
        return kept
    }
}

/// Where a Space was left, kept on this device by Space id (device-only, as `PlaceStore`):
/// the account shown, its split inbox category, and whether All inboxes was picked.
nonisolated struct SpacePlaceStore: @unchecked Sendable {
    // UserDefaults is thread-safe; nil keeps nothing (the sample mail, previews, tests).
    private let defaults: UserDefaults?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }

    static let nowhere = SpacePlaceStore(defaults: nil)

    private static let key = "Place.Spaces"

    nonisolated private struct Kept: Codable {
        var account: String
        var split: String?
        var allInboxes: Bool
    }

    private var all: [String: Kept] {
        get {
            guard let data = defaults?.data(forKey: Self.key) else { return [:] }
            return (try? JSONDecoder().decode([String: Kept].self, from: data)) ?? [:]
        }
        nonmutating set {
            defaults?.set(try? JSONEncoder().encode(newValue), forKey: Self.key)
        }
    }

    /// Where the Space was left, when it was.
    func place(_ space: String) -> PlaceStore.Place? {
        all[space].map { kept in
            PlaceStore.Place(
                account: kept.account,
                split: kept.split.flatMap(SplitCategory.init(saved:)),
                allInboxes: kept.allInboxes
            )
        }
    }

    func keep(_ place: PlaceStore.Place, for space: String) {
        all[space] = Kept(account: place.account, split: place.split?.saved, allInboxes: place.allInboxes)
    }

    /// Forgets the places of the Spaces not in `spaces` (deleted, or replaced by a backup).
    func keepOnly(_ spaces: [String]) {
        let kept = Set(spaces)
        let places = all
        let left = places.filter { kept.contains($0.key) }
        if left.count != places.count { all = left }
    }
}

/// Spaces, as on the Mac: named groups of accounts, one shown at a time. With two or more
/// (`hasSpaces`), Mailboxes' accounts, All inboxes and every account's mailboxes, the
/// unread they add up, search, the iPad's sidebar and the From menu are the Space shown's
/// (`spaceAccounts`); sync, notifications (but a muted Space's), the badge, push, Settings ›
/// Accounts and backups stay every account's. The account shown is always in the Space
/// shown, unless that Space has none (`isInEmptySpace`).
extension AppModel {
    /// There are Spaces: two or more.
    var hasSpaces: Bool { !spaces.isEmpty }

    /// The Space shown; nil without Spaces.
    var shownSpace: NimbraCore.Space? { spaces.first { $0.id == activeSpace } }

    /// The accounts listed in the Space shown, in order: every account without Spaces.
    var spaceAccounts: [Account] {
        guard hasSpaces else { return accounts }
        return spaceAccountIDs.compactMap { id in accounts.first { $0.id == id } }
    }

    /// A Space with no account in it is shown: Mailboxes offers to add one or move one here.
    var isInEmptySpace: Bool { hasSpaces && spaceAccountIDs.isEmpty }

    /// The accounts in a Space, in their order, those turned off too: Settings lists them.
    func accounts(in space: NimbraCore.Space) -> [Account] {
        allAccounts.filter { $0.space == space.id }
    }

    /// The Space an account is in; nil without Spaces.
    func space(of account: Account.ID) -> NimbraCore.Space? {
        guard let id = self.account(account)?.space, !id.isEmpty else { return nil }
        return spaces.first { $0.id == id }
    }

    /// Whether an account's Space is muted: its new mail and snoozes do not notify.
    func isSpaceMuted(_ account: Account.ID) -> Bool {
        space(of: account)?.muted ?? false
    }

    /// An account whose notifications are silent: its own switch is off, its Space is muted,
    /// or it is turned off.
    func isQuiet(_ account: Account.ID) -> Bool {
        !notifies(account) || isSpaceMuted(account) || self.account(account)?.isOff == true
    }

    /// The accounts whose notifications are silent (`isQuiet`).
    var quietAccounts: Set<Account.ID> {
        Set(accounts.map(\.id).filter { isQuiet($0) })
    }

    /// Unread in another Space's accounts' inboxes, for its dot in the switcher; 0 for the
    /// Space shown. A muted Space counts too: its dot is grey.
    func spaceUnread(_ space: NimbraCore.Space) -> Int {
        guard space.id != activeSpace else { return 0 }
        return accounts(in: space).filter { !$0.isOff }.reduce(0) { $0 + inboxUnread($1.id) }
    }

    /// A new Space's colour: the palette's first that no Space has yet (none when all are taken).
    var newSpaceColor: String? {
        Self.palette.map(\.hex).first { hex in !spaces.contains { $0.color?.lowercased() == hex } }
    }

    /// The localized name of the first Space, made with the second.
    static var firstSpaceName: String {
        String(localized: "Personal", comment: "Spaces: the name of the first Space, which holds every account, made with the second one.")
    }

    // MARK: Reading

    /// The Spaces as the engine has them now. Memory only.
    func reloadSpaces() async {
        guard let state = await engine(work: { SpaceState(engine: $0) }) else { return }
        applySpaces(state)
    }

    /// Takes in what the engine says of the Spaces; places of Spaces gone are forgotten.
    func applySpaces(_ state: SpaceState) {
        if spaces != state.spaces { spaces = state.spaces }
        if activeSpace != state.active { activeSpace = state.active }
        if spaceAccountIDs != state.accounts { spaceAccountIDs = state.accounts }
        spaceDefaultAccountID = state.defaultAccount
        spacePlaces.keepOnly(state.spaces.map(\.id))
    }

    /// The account shown is in another Space than the one shown (the launch's, or it was
    /// moved): that Space is shown, so Mailboxes lists the account it shows. An empty Space
    /// shown stays, unless it was the account shown that just left it (`wasIn`: the Space
    /// shown's accounts before).
    func followShownAccount(wasIn previous: [Account.ID] = []) async {
        guard hasSpaces, let id = accountID, let space = account(id)?.space,
              !space.isEmpty, space != activeSpace,
              !spaceAccountIDs.isEmpty || previous.contains(id) else { return }
        guard await engine(work: { try $0.switchSpace(spaceId: space) }) != nil else { return }
        await reloadSpaces()
        spaceChanged()
    }

    /// The Space shown, or its accounts, changed: every account's lists were the other
    /// accounts', so they go (listed again when shown), and All inboxes goes with fewer than
    /// two accounts.
    func spaceChanged() {
        spaceGeneration += 1
        reconnecting = []
        let every = listings.keys.filter(\.isEveryAccount)
        for key in every { listings[key] = nil }
        forgetSenderGroups { $0.isEveryAccount || !spaceAccountIDs.contains($0.account) }
        everyPerAccount = [:]
        allInboxesParts = [:]
        everyMessagesNext = [:]
        if spaceAccountIDs.count < 2, showsEveryAccount { showsEveryAccount = false }
        if let searched = searchAccount, hasSpaces, !spaceAccountIDs.contains(searched) { searchAccount = nil }
        waitingMail = []
        // What Search found was another Space's mail.
        searchResults = []
        searchNextPages = [:]
        searchHub = SearchHub()
        people = []
    }

    // MARK: Switching

    /// Shows a Space where it was left (`land`).
    func switchSpace(_ id: String) async {
        guard id != activeSpace, spaces.contains(where: { $0.id == id }) else { return }
        keepSpacePlace()
        guard await engine(report: true, work: { try $0.switchSpace(spaceId: id) }) != nil else { return }
        await reloadSpaces()
        spaceChanged()
        await land()
    }

    /// The next (`by` 1) or previous (-1) Space, without going round: a swipe on Mailboxes.
    func stepSpace(by step: Int) async {
        guard let index = spaces.firstIndex(where: { $0.id == activeSpace }) else { return }
        let next = index + step
        guard spaces.indices.contains(next) else { return }
        await switchSpace(spaces[next].id)
    }

    /// Keeps where the Space shown is, for when it is shown again.
    func keepSpacePlace() {
        guard hasSpaces, !isInEmptySpace, let id = accountID, spaceAccountIDs.contains(id) else { return }
        spacePlaces.keep(PlaceStore.Place(account: id, split: split, allInboxes: showsEveryAccount), for: activeSpace)
    }

    /// Opens the Space shown: where it was left, when that account is still in it (and, for
    /// All inboxes, it still has two accounts or more); else All inboxes with two or more;
    /// else its one account's Inbox. A Space with none is empty (`isInEmptySpace`).
    func land() async {
        let ids = spaceAccountIDs
        guard let first = ids.first else {
            showsEveryAccount = false
            return
        }
        let several = ids.count >= 2
        if let place = spacePlaces.place(activeSpace), ids.contains(place.account), several || !place.allInboxes {
            accountID = place.account
            split = place.split.flatMap { splits(place.account).contains($0) ? $0 : nil }
            showsEveryAccount = place.allInboxes
        } else {
            accountID = spaceDefaultAccountID.flatMap { ids.contains($0) ? $0 : nil } ?? first
            showsEveryAccount = several
        }
        await showInbox()
    }

    /// The Space of `account`, when another is shown: a notification's thread opens in its
    /// own Space, on its account (All inboxes when the Space has several).
    func showSpace(of account: Account.ID) async {
        guard hasSpaces, let space = self.account(account)?.space, !space.isEmpty, space != activeSpace else { return }
        keepSpacePlace()
        guard await engine(work: { try $0.switchSpace(spaceId: space) }) != nil else { return }
        await reloadSpaces()
        spaceChanged()
        accountID = account
        showsEveryAccount = spaceAccountIDs.count >= 2
        await showInbox()
    }

    // MARK: Changing

    /// New Space: made with its name, icon, colour and the checked accounts, then shown (from
    /// the switcher's +) or not (from Settings). With no Spaces yet, the accounts left out go
    /// in a first one ("Personal"); with none left out, the new Space stands alone. Its id;
    /// nil when it failed (the alert says why).
    @discardableResult
    func addSpace(name: String, icon: String?, color: String?, moving: [Account.ID], shows: Bool) async -> String? {
        let first = Self.firstSpaceName
        if shows { keepSpacePlace() }
        guard let id = await engine(report: true, work: { engine -> String in
            let id = try engine.makeSpace(firstName: first, name: name, icon: icon, color: color, accountIds: moving)
            if shows { try engine.switchSpace(spaceId: id) }
            return id
        }) else {
            await reloadAccounts()
            return nil
        }
        // Shown, the new Space opens on its own accounts: the account shown is not followed.
        await reloadAccounts(following: !shows)
        spaceChanged()
        if shows { await land() } else { await showInbox() }
        await spaceMutesChanged()
        return id
    }

    /// Edit Space, an icon or a colour from its menu: its name (empty keeps it), icon and colour.
    func updateSpace(_ id: String, name: String, icon: String?, color: String?) async {
        guard await engine(report: true, work: { try $0.updateSpace(spaceId: id, name: name, icon: icon, color: color) }) != nil else { return }
        await reloadSpaces()
    }

    /// Mute notifications or Unmute: the Space's accounts still sync, but notify about
    /// nothing and leave the badge.
    func muteSpace(_ id: String, muted: Bool) async {
        guard await engine(report: true, work: { try $0.muteSpace(spaceId: id, muted: muted) }) != nil else { return }
        await reloadSpaces()
        await spaceMutesChanged()
    }

    /// Hide from badge or Show on badge: the Space's unread is left out of the app icon's
    /// badge, or counted again. Its new mail still notifies, unlike a muted Space's.
    func hideSpaceFromBadge(_ id: String, hidden: Bool) async {
        guard await engine(report: true, work: { try $0.hideSpaceFromBadge(spaceId: id, hidden: hidden) }) != nil else { return }
        await reloadSpaces()
        await updateBadge()
    }

    /// Delete Space, confirmed: its accounts go to the first Space left (no mail is
    /// touched); with the last one, there are no Spaces. Shown, the Space it fell to opens.
    func removeSpace(_ id: String) async {
        let wasShown = id == activeSpace
        guard await engine(report: true, work: { try $0.removeSpace(spaceId: id) }) != nil else { return }
        await reloadAccounts(following: !wasShown)
        spaceChanged()
        if wasShown { await land() } else { await showInbox() }
        await spaceMutesChanged()
    }

    /// A Space dragged to place `to` in the switcher.
    func moveSpace(_ id: String, to: Int) async {
        guard await engine(report: true, work: { try $0.moveSpace(spaceId: id, to: UInt32(max(to, 0))) }) != nil else { return }
        await reloadSpaces()
    }

    /// Puts an account in a Space (Settings, the account's page, an empty Space's Move here).
    /// Moved into the empty Space shown, that Space opens on it; the account shown moved
    /// away, its new Space is shown.
    func setAccountSpace(_ account: Account.ID, to space: String) async {
        guard self.account(account)?.space != space else { return }
        let fillsShown = isInEmptySpace && space == activeSpace
        guard await engine(report: true, work: { try $0.setAccountSpace(accountId: account, spaceId: space) }) != nil else { return }
        if fillsShown {
            accountID = account
            await reloadAccounts(following: false)
            spaceChanged()
            showsEveryAccount = false
        } else {
            await reloadAccounts()
            spaceChanged()
        }
        await showInbox()
        await spaceMutesChanged()
    }

    /// The Spaces' mutes or members changed: the badge leaves muted Spaces out, and the
    /// snoozes' returns and the push snapshot follow (`isQuiet`).
    func spaceMutesChanged() async {
        await updateBadge()
        await scheduleSnoozeReturns()
        await writePushSnapshot()
    }
}
