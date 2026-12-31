import NimbraCore
import SwiftUI

/// A place the bar's folder button can open: a mailbox, Scheduled or the templates.
struct BarFolder: Identifiable {
    let list: ListChoice
    let icon: NimbraIcon
    let name: String
    var count = 0

    var id: ListChoice { list }
}

/// What the folder button lists and shows: the mailboxes of the account the round button is
/// on, or of all of them together.
extension AppModel {
    private var showsAllTogether: Bool { showsEveryAccount && spaceAccounts.count > 1 }

    /// The mailboxes but the inbox, in the engine's order, Scheduled after Snoozed while
    /// something waits, and the templates last.
    var barFolders: [BarFolder] {
        var folders: [BarFolder] = []
        if !isInEmptySpace {
            let every = showsAllTogether
            let account = accountID ?? ""
            let mailboxes = every ? everyAccountMailboxes : self.mailboxes(account, in: .mailboxes).map(\.mailbox)
            let scheduled = every ? ScheduledList.every : ScheduledList(account: account)
            let waiting = self.scheduled(in: scheduled).count
            for mailbox in mailboxes where mailbox != .inbox {
                let key = every ? ListingKey.every(mailbox) : ListingKey(account: account, mailbox: mailbox)
                folders.append(BarFolder(
                    list: .listing(key), icon: mailbox.icon, name: folderName(.listing(key)),
                    count: every ? everyCount(mailbox) : count(mailbox, in: account)
                ))
                if mailbox == .snoozed, waiting > 0 {
                    folders.append(BarFolder(list: .scheduled(scheduled), icon: .clockArrowUp, name: folderName(.scheduled(scheduled)), count: waiting))
                }
            }
        }
        folders.append(BarFolder(list: .templates, icon: .fileText, name: folderName(.templates)))
        return folders
    }

    /// The one account whose labels can be listed; nil with every account shown.
    var barLabelsAccount: Account? { showsAllTogether || isInEmptySpace ? nil : account }

    func folderName(_ list: ListChoice) -> String {
        switch list {
        case .inbox: return String(localized: "Inbox")
        case .scheduled: return String(localized: "Scheduled")
        case .templates: return String(localized: "Templates")
        case .calendar: return String(localized: "Calendar")
        case .listing(let key):
            if let title = key.mailbox.title { return String(localized: title) }
            guard case .label(let id) = key.mailbox else { return "" }
            if let label = labels(key.account).first(where: { $0.id == id }) {
                return label.name.split(separator: "/").last.map(String.init) ?? label.name
            }
            return sharedFolder(id, in: key.account)?.title ?? ""
        }
    }

    func folderIcon(_ list: ListChoice) -> NimbraIcon {
        switch list {
        case .inbox: .inbox
        case .scheduled: .clockArrowUp
        case .templates: .fileText
        case .calendar: .calendar
        case .listing(let key): key.mailbox.icon
        }
    }

    /// The same place once another account or Space shows: its own mailbox of that name, or
    /// the inbox when it has none (a label is one account's).
    func followed(_ list: ListChoice) -> ListChoice {
        switch list {
        case .inbox, .templates, .calendar:
            return list
        case .scheduled:
            guard !isInEmptySpace else { return .inbox }
            return .scheduled(showsAllTogether ? .every : ScheduledList(account: accountID))
        case .listing(let key):
            guard !isInEmptySpace, let accountID else { return .inbox }
            if showsAllTogether {
                return everyAccountMailboxes.contains(key.mailbox) ? .listing(.every(key.mailbox)) : .inbox
            }
            if key.account == accountID { return list }
            if case .label = key.mailbox { return .inbox }
            guard mailboxes(accountID, in: .mailboxes).contains(where: { $0.mailbox == key.mailbox }) else { return .inbox }
            return .listing(ListingKey(account: accountID, mailbox: key.mailbox))
        }
    }

    /// The label shown was deleted.
    func isGone(_ list: ListChoice) -> Bool {
        guard case .listing(let key) = list, case .label(let id) = key.mailbox, mailboxes[key.account]?.isEmpty == false else { return false }
        return !labels(key.account).contains { $0.id == id } && sharedFolder(id, in: key.account) == nil
    }
}
