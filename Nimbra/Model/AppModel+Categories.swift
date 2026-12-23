import Foundation
import NimbraCore

/// The accounts whose categories were chosen on this device, kept in its defaults: account
/// ids only. A Gmail account not in it keeps Gmail's own names for its categories.
nonisolated struct CategoryStore: @unchecked Sendable {
    // UserDefaults is thread-safe; nil keeps nothing (the sample mail, previews).
    private let defaults: UserDefaults?
    private static let key = "Categories.Chosen"

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
    }

    static let nowhere = CategoryStore(defaults: nil)

    var chosen: Set<Account.ID> {
        get { Set(defaults?.stringArray(forKey: Self.key) ?? []) }
        nonmutating set { defaults?.set(newValue.sorted(), forKey: Self.key) }
    }
}

/// A sender whose mail can be put in a category for good ("Always show in…"), and where it
/// goes now.
nonisolated struct SenderSorting: Equatable, Sendable {
    let account: Account.ID
    let name: String
    let address: String
    /// Nil: Automatic, where their mail says it belongs.
    let chosen: InboxCategory?
    let choices: [InboxCategory]
    /// How the account's inbox is divided: it names the choices.
    let style: CategoryStyle
}

nonisolated extension InboxCategory {
    /// Its name in "Always show in…", as the account's inbox is divided.
    func title(in style: CategoryStyle) -> LocalizedStringResource {
        switch self {
        case .people: "People"
        case .newsletters: "Newsletters"
        case .updates: style == .importantOther ? "Important" : "Notifications"
        case .forums: style == .importantOther ? "Other" : "Notifications"
        }
    }
}

/// Inbox categories, as on the Mac: how each account's inbox is divided (off, People,
/// Notifications and Newsletters, or Important and Other), which of it notifies, and the
/// category a sender's mail always goes to. Nothing changes until the person chooses, and
/// nothing is ever moved in Gmail until Sort on Gmail too is turned on.
extension AppModel {
    // MARK: Names

    /// Whether Gmail's own names are used for the categories: a Gmail account's until a style
    /// is chosen here. `account` nil: the inbox shown, merged or not, where every account
    /// with categories must agree.
    func namesAsGmail(_ account: Account.ID? = nil) -> Bool {
        let named = account.map { [$0] } ?? (isInboxMerged || showsEveryAccount
            ? spaceAccounts.map(\.id).filter { hasSplitInbox($0) }
            : [accountID].compactMap(\.self))
        return named.allSatisfy { id in
            self.account(id)?.kind == .gmail && !chosenCategories.contains(id)
        }
    }

    /// A category's name in an account's inbox, or (nil) in the inbox shown.
    func title(of category: SplitCategory, in account: Account.ID? = nil) -> LocalizedStringResource {
        category.title(asGmail: namesAsGmail(account))
    }

    /// A mailbox's name as its list is titled; nil for a label, whose name is its own.
    func title(of key: ListingKey) -> LocalizedStringResource? {
        guard let category = SplitCategory(key.mailbox) else { return key.mailbox.title }
        return title(of: category, in: key.isEveryAccount ? nil : key.account)
    }

    // MARK: An account's

    /// How an account's inbox is divided, for its settings and "Always show in…". Memory only.
    func loadCategories(_ account: Account.ID) async {
        chosenCategories = categoryStore.chosen
        guard let read = await engine(for: account, work: { try $0.inboxCategories(accountId: account) }) else { return }
        categories[account] = read
    }

    /// Settings › an account › Inbox categories: its inbox divided as `style` says, shown at
    /// once from the mail kept here and sorted as the inbox is next listed. Disk, then network.
    func setCategoryStyle(_ style: CategoryStyle, for account: Account.ID) async {
        guard categories[account]?.style != style,
              await engine(for: account, report: true, work: { try $0.setCategoryStyle(accountId: account, style: style) }) != nil else { return }
        categoryStore.chosen.insert(account)
        await loadCategories(account)
        await loadMailboxes(account)
        // MARK: Push: which mail notifies follows the style.
        await syncPush()
        await sortedAgain(account)
    }

    /// Sort on Gmail too: from then on Nimbra moves automated mail out of Primary in Gmail
    /// itself, on every device. The screen explains it and asks first; off again, what was
    /// moved stays. Disk, then network.
    func setSortsOnGmail(_ on: Bool, for account: Account.ID) async {
        guard self.account(account)?.kind == .gmail,
              await engine(for: account, report: true, work: { try $0.setSortOnGmail(accountId: account, on: on) }) != nil else { return }
        await loadCategories(account)
        if on { await sortedAgain(account) }
    }

    /// Notify only for important mail: People and Notifications, or Important. The lists keep
    /// all of it. Disk.
    func setImportantOnly(_ on: Bool, for account: Account.ID) async {
        guard await engine(for: account, report: true, work: { try $0.setImportantOnly(accountId: account, on: on) }) != nil else { return }
        await loadCategories(account)
        // MARK: Push: the extension cannot tell what is important (`pushTellsTooMuch`).
        await syncPush()
    }

    /// The account was removed: its choice goes with it.
    func forgetCategories(_ account: Account.ID) {
        categories[account] = nil
        categoryStore.chosen.remove(account)
        chosenCategories = categoryStore.chosen
    }

    /// Whether only the account's important mail notifies now.
    func notifiesImportantOnly(_ account: Account.ID) -> Bool {
        guard let sorting = categories[account] else { return false }
        return sorting.importantOnly && sorting.style != .off
    }

    /// An account's inbox is divided otherwise now: its categories' lists are made again, and
    /// the inbox shown is listed.
    private func sortedAgain(_ account: Account.ID) async {
        listings = listings.filter { key, _ in
            SplitCategory(key.mailbox) == nil || (key.account != account && !key.isEveryAccount)
        }
        // The category shown may be gone: the whole inbox then.
        if split != shownSplit { split = shownSplit }
        await showInbox()
    }

    // MARK: A sender's

    /// Whether a thread's menu offers "Always show in…": only while Nimbra sorts the account's
    /// inbox (never a Gmail that is not sorted there), and for someone else's mail.
    func sortsSender(_ id: MailThread.ID) -> Bool {
        guard categories[id.account]?.choices.isEmpty == false else { return false }
        guard let address = thread(id)?.sender?.email, !address.isEmpty else { return true }
        return !isOwnAddress(address)
    }

    /// The thread's sender and where their mail goes. Nil when nobody else wrote it, or when
    /// it cannot be asked: a failure is never shown as Automatic. Network when the thread was
    /// not read yet.
    func senderSorting(_ id: MailThread.ID) async -> SenderSorting? {
        let account = id.account
        guard let sorting = await engine(for: account, report: true, work: { try $0.inboxCategories(accountId: account) }),
              !sorting.choices.isEmpty,
              let person = await sender(of: id), !person.email.isEmpty, !isOwnAddress(person.email) else { return nil }
        let address = person.email
        // As read, nil included: only a failure is no answer.
        let read = await engine(for: account, report: true) { [try $0.senderCategory(accountId: account, address: address)] }
        guard let chosen = read?.first else { return nil }
        return SenderSorting(
            account: account, name: person.name.isEmpty ? address : person.name, address: address,
            chosen: chosen, choices: sorting.choices, style: sorting.style
        )
    }

    /// "Always show in…": the sender's mail goes to `category` from now on, or with nil where
    /// it says it belongs. The engine keeps the choice; on Gmail it also asks for their
    /// conversations to be moved and does not say when Gmail refused, so the toast only says
    /// what is known. Network.
    func alwaysShow(_ sender: SenderSorting, in category: InboxCategory?) async {
        let account = sender.account
        let address = sender.address
        guard await engine(for: account, report: true, work: {
            try $0.chooseSenderCategory(accountId: account, address: address, category: category)
        }) != nil else { return }
        let onGmail = self.account(account)?.kind == .gmail
        show(Toast(icon: .inbox, text: Self.sorted(sender, in: category, onGmail: onGmail), duration: Toast.telling))
        await refreshInbox()
    }

    static func sorted(_ sender: SenderSorting, in category: InboxCategory?, onGmail: Bool) -> String {
        let name = sender.name
        guard let category else { return String(localized: "Nimbra sorts mail from \(name) by itself again.") }
        let place = String(localized: category.title(in: sender.style))
        return onGmail
            ? String(localized: "Nimbra will ask Gmail to keep mail from \(name) in \(place).")
            : String(localized: "Mail from \(name) now goes to \(place).")
    }
}
