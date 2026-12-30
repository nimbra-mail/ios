import Foundation
import NimbraCore

/// Group mail by sender over the sample mail: a conversation with one other address shares
/// a row with the rest of theirs, and each such sender has two older ones on the server.
extension SampleEngine {
    func senderGroups(accountId: String?, mailbox: Mailbox, options: GroupOptions, rows: [NimbraCore.ThreadRow]) -> [SenderGroup] {
        switch mailbox {
        case .sent, .drafts, .snoozed, .reminders, .starred:
            return []
        default:
            break
        }
        var order: [String] = []
        var groups: [String: [NimbraCore.ThreadRow]] = [:]
        for var row in rows where !(options.unreadOnly && !row.unread) && !(options.starredApart && row.starred) {
            row.accountId = row.accountId ?? accountId
            guard let sender = Self.other(row) else { continue }
            if groups[sender] == nil { order.append(sender) }
            groups[sender, default: []].append(row)
        }
        return order.compactMap { sender in
            let threads = groups[sender, default: []].sorted { $0.timestampMs > $1.timestampMs }
            return threads.count >= 2 ? SenderGroup(sender: sender, threads: threads) : nil
        }
    }

    /// The one address other than the user's own a row is with.
    private static func other(_ row: NimbraCore.ThreadRow) -> String? {
        let mine = Set(SampleData.accounts.flatMap { [$0.email] + $0.aliases.map(\.address) }.map { $0.lowercased() })
        let addresses = (row.senders + row.recipients).map(\.address) + [row.senderAddress].compactMap(\.self)
        let others = Set(addresses.map { $0.lowercased() }).subtracting(mine)
        return others.count == 1 ? others.first : nil
    }

    func senderThreads(accountId: String, mailbox: Mailbox, address: String, unreadOnly: Bool, page: String?) throws -> ThreadPage {
        if offline { throw NimbraError.Offline }
        let listed = try cachedThreads(accountId: accountId, mailbox: mailbox).filter { Self.other($0) == address }
        guard !unreadOnly, let newest = listed.first, let oldest = listed.last else {
            return ThreadPage(threads: listed.filter(\.unread), nextPage: nil)
        }
        let subjects = ["Your monthly statement", "A change to your payout schedule"]
        let older = subjects.enumerated().map { index, subject in
            let number = index + 1
            var row = newest
            row.id = "\(newest.id)-older\(number)"
            row.subject = subject
            row.timestampMs = oldest.timestampMs - Int64(number) * 8 * 86_400_000
            row.unread = false
            row.starred = false
            return row
        }
        return ThreadPage(threads: older, nextPage: nil)
    }

    /// `-GroupBySender YES`: two more from Stripe in the work inbox, so one sender has
    /// several conversations to share a row.
    static func groupedMail(now: Date = .now) -> [SampleData.Item] {
        let sent = [("Your invoice is ready", -3600.0, true), ("Payout schedule updated", -90_000.0, false)]
        return sent.enumerated().map { index, mail in
            SampleData.Item(thread: MailThread(
                id: MailThread.ID(account: SampleData.work.id, thread: "stripe\(index)"),
                subject: mail.0,
                messages: [Message(from: SampleData.stripe, to: [SampleData.me], date: now.addingTimeInterval(mail.1), body: mail.0, unread: mail.2)]
            ), category: .primary)
        }
    }

    /// The token of the page a sample inbox leaves unloaded while mail is grouped, so a
    /// group's count ends in "+".
    static let olderPage = "older"
}
