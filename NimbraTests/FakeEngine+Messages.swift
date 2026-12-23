import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// Inbox categories, and mail one message a row, as the engine answers for them.
nonisolated extension FakeEngine {
    // MARK: Inbox categories

    /// Gmail's own names until a style is chosen; the other accounts' inboxes whole.
    static func categories(
        _ style: CategoryStyle, sortOnGmail: Bool = false, importantOnly: Bool = false, choices: [InboxCategory] = []
    ) -> InboxCategories {
        InboxCategories(style: style, sortOnGmail: sortOnGmail, importantOnly: importantOnly, choices: choices)
    }

    func inboxCategories(accountId: String) throws -> InboxCategories {
        try failing("inboxCategories")
        return state.withLock { state in
            let isGmail = state.accounts.first { $0.id == accountId }?.kind == .gmail
            return state.categories[accountId] ?? Self.categories(isGmail ? .categories : .off)
        }
    }

    private func change(_ accountId: String, _ change: (inout InboxCategories) -> Void) throws {
        var categories = try inboxCategories(accountId: accountId)
        change(&categories)
        let changed = categories
        state.withLock { $0.categories[accountId] = changed }
    }

    func setCategoryStyle(accountId: String, style: CategoryStyle) throws {
        try record("setCategoryStyle \(accountId) \(style)", "setCategoryStyle")
        try change(accountId) { $0.style = style }
    }

    func setImportantOnly(accountId: String, on: Bool) throws {
        try record("setImportantOnly \(accountId) \(on)", "setImportantOnly")
        try change(accountId) { $0.importantOnly = on }
    }

    func setSortOnGmail(accountId: String, on: Bool) throws {
        try record("setSortOnGmail \(accountId) \(on)", "setSortOnGmail")
        try change(accountId) { $0.sortOnGmail = on }
    }

    func senderCategory(accountId: String, address: String) throws -> InboxCategory? {
        try failing("senderCategory")
        return state.withLock { $0.senderCategories[address.lowercased()] }
    }

    func chooseSenderCategory(accountId: String, address: String, category: InboxCategory?) throws {
        try record("choose \(address) \(category.map { "\($0)" } ?? "automatic")", "chooseSenderCategory")
        state.withLock { $0.senderCategories[address.lowercased()] = category }
    }

    // MARK: One message a row

    /// `page` nil: the first, `messagePages[key]`; else the page of that name.
    func messagesPage(accountId: String, mailbox: Mailbox, page: String?, limit: UInt32) throws -> ThreadPage {
        try record("messages \(accountId) \(mailbox) \(page ?? "first") \(limit)", "messagesPage")
        try failing("messagesPage \(accountId)")
        return state.withLock { state in
            let answer = page.map { state.nextMessages[$0] } ?? state.messagePages[ListingKey(account: accountId, mailbox: mailbox)]
            return answer ?? ThreadPage(threads: [], nextPage: nil)
        }
    }

    /// One message, by its row's id; as the engine, gone when it is not there.
    func readMessage(accountId: String, rowId: String) throws -> NimbraCore.MailThread {
        try record("readMessage \(rowId)", "readMessage")
        guard let thread = state.withLock({ $0.threads[rowId] }) else { throw NimbraError.NotFound }
        return thread
    }

    func searchMessages(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage {
        try record("searchMessages \(query)", "searchMessages")
        return state.withLock { $0.foundMessages }
    }

    func searchAttachmentFacts(accountId: String, query: String, threadIds: [String], newestMs: Int64) throws -> [AttachmentFacts] {
        try failing("searchAttachmentFacts")
        return state.withLock { state in
            threadIds.map { AttachmentFacts(files: state.withFiles.contains($0), invite: nil) }
        }
    }
}
