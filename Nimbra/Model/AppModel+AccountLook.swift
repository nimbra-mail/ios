import Foundation
import NimbraCore

/// An account's name and colour, a label's colour, and what each account keeps on this
/// iPhone (Settings › an account), as the Mac's account page and label sheet have them.
extension AppModel {
    /// The colours an account or a label can be given, in the Mac's order (Gmail's own).
    var palette: [PaletteColor] { Self.palette }

    nonisolated static let palette = NimbraCore.colorPalette()

    /// The colours accounts that chose none take, in turn: `palette`'s, so that the first few
    /// are easy to tell apart. Red comes last: on a row of mail it reads as an alert.
    nonisolated static let automaticAccountColors = [
        "#4a86e8", // Blue
        "#ffad47", // Orange
        "#16a766", // Green
        "#a479e2", // Purple
        "#2da2bb", // Teal
        "#f691b3", // Pink
        "#fad165", // Yellow
        "#43d692", // Mint
        "#999999", // Gray
        "#fb4c2f", // Red
    ]

    // MARK: Name and colour

    /// What the account is called where accounts are listed ("Work"); empty shows its
    /// domain again. Shown at once, then as the engine kept it (one line, trimmed, held
    /// to a length); put back when it is refused. Disk.
    func setAccountNickname(_ id: Account.ID, _ nickname: String) async {
        let nickname = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let index = allAccounts.firstIndex(where: { $0.id == id }), allAccounts[index].nickname != nickname else { return }
        let before = allAccounts[index].nickname
        allAccounts[index].nickname = nickname
        guard await engine(for: id, report: true, work: { try $0.setAccountNickname(accountId: id, nickname: nickname) }) != nil else {
            if let index = allAccounts.firstIndex(where: { $0.id == id }) { allAccounts[index].nickname = before }
            return
        }
        await rereadLook(id)
    }

    /// The account's colour, one of `palette`'s, or nil for the app's own. Disk.
    func setAccountColor(_ id: Account.ID, _ color: String?) async {
        guard let index = allAccounts.firstIndex(where: { $0.id == id }), allAccounts[index].color != color else { return }
        let before = allAccounts[index].color
        allAccounts[index].color = color
        guard await engine(for: id, report: true, work: { try $0.setAccountColor(accountId: id, color: color) }) != nil else {
            if let index = allAccounts.firstIndex(where: { $0.id == id }) { allAccounts[index].color = before }
            return
        }
        await rereadLook(id)
    }

    /// The colour (`#rrggbb`) beside an account's name on its rows in a list of several
    /// accounts, and among the bar's accounts, by the rule of the Mac's `stripe_hex`: the one
    /// chosen for it, else, in the accounts' order, the `automaticAccountColors` no account
    /// chose, in turn, so no two look alike (all of them again once every colour is
    /// chosen). Nil with one account, which has no rows to tell apart, and for an account no
    /// longer there.
    func accountStripe(_ id: Account.ID) -> String? {
        guard accounts.count > 1, let index = allAccounts.firstIndex(where: { $0.id == id }) else { return nil }
        return Self.stripe(chosen: allAccounts.map(\.color), index: index, palette: Self.automaticAccountColors)
    }

    /// `accountStripe`'s rule, for `chosen`, each account's own colour in order.
    nonisolated static func stripe(chosen: [String?], index: Int, palette: [String]) -> String? {
        guard chosen.indices.contains(index), !palette.isEmpty else { return nil }
        func valid(_ hex: String?) -> Bool {
            guard let hex else { return false }
            return hex.count == 7 && hex.first == "#" && hex.dropFirst().allSatisfy(\.isHexDigit)
        }
        if let own = chosen[index], valid(own) { return own }
        let free = palette.filter { hex in !chosen.contains { $0?.caseInsensitiveCompare(hex) == .orderedSame } }
        let nth = chosen[..<index].filter { !valid($0) }.count
        if free.isEmpty { return palette[nth % palette.count] }
        return free[nth % free.count]
    }

    /// The account's nickname and colour as the engine kept them.
    private func rereadLook(_ id: Account.ID) async {
        guard let kept = await engine(work: { $0.accounts().first { $0.id == id } }) ?? nil,
              let index = allAccounts.firstIndex(where: { $0.id == id }) else { return }
        allAccounts[index].nickname = kept.nickname
        allAccounts[index].color = kept.color
    }

    // MARK: Label colours

    /// A label's colour, or nil for none: in Gmail too where Gmail keeps label colours,
    /// else on this iPhone. Shown at once, put back when refused. Whether it was kept.
    /// Network (Gmail), else disk.
    @discardableResult
    func setLabelColor(_ label: MailLabel, _ color: String?, in account: Account.ID) async -> Bool {
        guard label.color != color else { return true }
        let before = mailboxes[account]
        mailboxes[account] = before?.map { entry in
            guard case .label(let id) = entry.mailbox, id == label.id else { return entry }
            var entry = entry
            entry.color = color
            return entry
        }
        guard await engine(for: account, report: true, work: {
            try $0.setLabelColor(accountId: account, labelId: label.id, color: color)
        }) != nil else {
            mailboxes[account] = before
            return false
        }
        reached(account)
        await loadMailboxes(account)
        return true
    }

    /// The colour of the account's label with this name (`#rrggbb`), for its pill's dot;
    /// nil for none (the pill's accent).
    func labelColor(named name: String, in account: Account.ID) -> String? {
        (mailboxes[account] ?? []).first { $0.section == .labels && $0.name == name }?.color
    }

    // MARK: Storage

    /// What each account takes on this iPhone, read again. Disk.
    func loadStorage() async {
        guard let list = await engine(work: { $0.storage() }) else { return }
        accountStorage = Dictionary(list.map { ($0.accountId, $0.bytes) }, uniquingKeysWith: { first, _ in first })
    }

    /// Clears what one account keeps on this iPhone, as Privacy's Clear does for every
    /// account: its lists and threads, its blocked senders and learnt addresses. Its mail on
    /// the server, its sign-in and its settings stay, and so do its snoozes and reminders and
    /// what waits to be sent; its mailboxes download again as they are opened.
    /// Whether it was cleared. Disk.
    @discardableResult
    func clearAccountMail(_ id: Account.ID) async -> Bool {
        guard !clearingAccounts.contains(id) else { return false }
        clearingAccounts.insert(id)
        defer { clearingAccounts.remove(id) }
        await stopSearchHub()
        guard await engine(for: id, report: true, work: { try $0.clearAccountMail(accountId: id) }) != nil else { return false }
        // Its inbox is no longer known to be empty until it is listed again.
        firstSyncStore.forget(id)
        listings = listings.filter { $0.key.account != id }
        // Its rows in the lists of every account too.
        for key in listings.keys where key.isEveryAccount { listings[key]?.threads.removeAll { $0.id.account == id } }
        allInboxesParts[id] = nil
        forgetSenderGroups { $0.isEveryAccount || $0.account == id }
        searchResults.removeAll { $0.id.account == id }
        opened = opened.filter { $0.key.account != id }
        blockedSenders[id] = nil
        forgetRecentSearches()
        forgetReadMail(of: id)
        // A chosen picture stays; the provider's comes back as the engine has it.
        if !chosenPictures.contains(id) { accountPhotos[id] = nil }
        await loadStorage()
        // MARK: Widgets
        forgetWidgetMail(of: id)
        await updateWidgets()
        if accountID == id || showsEveryAccount { await showInbox() }
        return true
    }
}
