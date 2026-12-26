import Foundation
import NimbraCore

/// The sample mail's Gatekeeper: the accounts it is on for, and who waits there. The work
/// account's four people write once it is on.
nonisolated struct SampleGatekeeper: Sendable {
    struct Answer: Sendable {
        let accepted: Bool
        let items: [SampleData.Item]
    }

    var on: Set<String> = []
    var held: [SampleData.Item] = []
    /// By account and lowercased address, for Undo.
    var answers: [String: Answer] = [:]
    /// Those four came already.
    private var arrived: Set<String> = []

    /// Turned on for an account: its new senders write.
    mutating func turnOn(_ account: String) {
        on.insert(account)
        guard arrived.insert(account).inserted else { return }
        held += SampleData.waiting().filter { $0.thread.id.account == account }
    }

    /// Takes a sender's mail off what waits.
    mutating func take(account: String, address: String) -> [SampleData.Item] {
        let taken = held.filter { $0.thread.id.account == account && $0.thread.sender?.email.lowercased() == address.lowercased() }
        let ids = Set(taken.map(\.thread.id))
        held.removeAll { ids.contains($0.thread.id) }
        return taken
    }

    /// An action on a thread that waits; false when it does not.
    mutating func apply(_ action: ThreadAction, to id: MailThread.ID, filing: (SampleData.Filed) -> Void) -> Bool {
        guard let index = held.firstIndex(where: { $0.thread.id == id }) else { return false }
        switch action {
        case .markRead: held[index].thread.isUnread = false
        case .markUnread: held[index].thread.isUnread = true
        case .star: held[index].thread.isStarred = true
        case .unstar: held[index].thread.isStarred = false
        case .done: filing(SampleData.Filed(thread: held.remove(at: index).thread, mailbox: .done))
        case .trash: filing(SampleData.Filed(thread: held.remove(at: index).thread, mailbox: .trash))
        case .spam: filing(SampleData.Filed(thread: held.remove(at: index).thread, mailbox: .spam))
        case .moveToInbox, .untrash, .notSpam: break
        }
        return true
    }
}

nonisolated extension SampleData {
    /// People who write to the work account for the first time.
    static func waiting(now: Date = .now, calendar: Calendar = .current) -> [Item] {
        let day = calendar.startOfDay(for: now)
        func at(_ days: Int, _ hour: Int, _ minute: Int) -> Date {
            let date = calendar.date(byAdding: .day, value: -days, to: day) ?? day
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date
        }
        func item(_ id: String, _ from: Person, _ subject: String, _ date: Date, _ body: String) -> Item {
            Item(thread: MailThread(
                id: MailThread.ID(account: work.id, thread: id), subject: subject,
                messages: [Message(from: from, to: [me], date: date, body: body, unread: true)], isUnread: true
            ), category: .primary)
        }
        return [
            item("new-nora", Person(name: "Nora Weiss", email: "nora.weiss@example.com", tone: .violet), "Question about your talk", at(0, 9, 32),
                 "Hi Luan,\n\nI was in the second row on Thursday and had one more question about how you handle offline mail.\n\nWould you have ten minutes next week?\n\nNora"),
            item("new-aurora", Person(name: "Hotel Aurora", email: "desk@aurora.example.com", tone: .amber), "Your booking in Lisbon", at(0, 8, 15),
                 "Hello,\n\nYour two rooms are booked from December 9 to 12. Breakfast is included.\n\nLet us know when you plan to arrive."),
            item("new-delta", Person(name: "Studio Delta", email: "team@delta.example.com", tone: .mint), "Quote for the spring campaign", at(0, 7, 50),
                 "Hello,\n\nHere is the quote you asked for on our site. It covers the shoot and two rounds of edits.\n\nIt stays valid until the end of January."),
            item("new-leads", Person(name: "BestPrice Leads", email: "sales@leads.example.com", tone: .rose), "Grow your sales by 300%", at(1, 16, 5),
                 "Hi there,\n\nI noticed your website could be getting a lot more visitors.\n\nCan I send you our price list?"),
        ]
    }
}
