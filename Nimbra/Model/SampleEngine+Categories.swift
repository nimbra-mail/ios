import Foundation
import NimbraCore

/// How the demo's inboxes are divided: whole, as the engine has them, until changed. The
/// sample's Gmail accounts start with Categories chosen, to show them.
nonisolated struct SampleCategories: Sendable {
    var kept: [String: InboxCategories] = [:]
    /// A sender's category as chosen, by account and lowercased address.
    var senders: [String: [String: InboxCategory]] = [:]

    /// Categories chosen for the Gmail ones of `accounts`.
    static func chosen(for accounts: [Account]) -> SampleCategories {
        let style = InboxCategories(style: .categories, sortOnGmail: false, importantOnly: false, choices: [])
        return SampleCategories(kept: Dictionary(uniqueKeysWithValues: accounts.filter { $0.kind == .gmail }.map { ($0.id, style) }))
    }

    /// The category a sample thread is in: its sender's as chosen, else the sample's own.
    func category(of item: SampleData.Item) -> SplitCategory {
        let sender = item.thread.sender?.email.lowercased() ?? ""
        return switch senders[item.thread.id.account]?[sender] {
        case nil: item.category ?? .primary
        case .people: .primary
        case .updates, .forums: .updates
        case .newsletters: .promotions
        }
    }

    func isIn(_ split: SplitCategory, _ item: SampleData.Item) -> Bool {
        let category = category(of: item)
        return switch split {
        case .important: category != .promotions
        case .other: category == .promotions
        default: category == split
        }
    }
}

nonisolated extension SampleEngine {
    /// The categories an account's inbox is divided in.
    func splits(_ accountId: String) throws -> [SplitCategory] {
        switch try inboxCategories(accountId: accountId).style {
        case .off: []
        case .categories: SplitCategory.categories
        case .importantOther: [.important, .other]
        }
    }

    private func isGmail(_ accountId: String) throws -> Bool {
        guard let account = accounts().first(where: { $0.id == accountId }) else { throw NimbraError.NotFound }
        return account.kind == .gmail
    }

    func inboxCategories(accountId: String) throws -> InboxCategories {
        let isGmail = try isGmail(accountId)
        var sorting = categoryBook.withLock { $0.kept[accountId] } ?? InboxCategories(
            style: .off, sortOnGmail: false, importantOnly: false, choices: []
        )
        sorting.choices = switch sorting.style {
        case _ where isGmail && !sorting.sortOnGmail: []
        case .off: []
        case .categories: [.people, .forums, .newsletters]
        case .importantOther: [.updates, .forums]
        }
        return sorting
    }

    func setCategoryStyle(accountId: String, style: CategoryStyle) throws {
        var sorting = try inboxCategories(accountId: accountId)
        sorting.style = style
        categoryBook.withLock { $0.kept[accountId] = sorting }
    }

    func setImportantOnly(accountId: String, on: Bool) throws {
        var sorting = try inboxCategories(accountId: accountId)
        sorting.importantOnly = on
        categoryBook.withLock { $0.kept[accountId] = sorting }
    }

    func setSortOnGmail(accountId: String, on: Bool) throws {
        guard try isGmail(accountId) else { throw NimbraError.Unsupported }
        var sorting = try inboxCategories(accountId: accountId)
        sorting.sortOnGmail = on
        categoryBook.withLock { $0.kept[accountId] = sorting }
    }

    func senderCategory(accountId: String, address: String) throws -> InboxCategory? {
        categoryBook.withLock { $0.senders[accountId]?[address.lowercased()] }
    }

    func chooseSenderCategory(accountId: String, address: String, category: InboxCategory?) throws {
        categoryBook.withLock { $0.senders[accountId, default: [:]][address.lowercased()] = category }
    }
}
