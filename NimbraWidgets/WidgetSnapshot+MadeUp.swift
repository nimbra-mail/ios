import Foundation

nonisolated extension WidgetSnapshot {
    /// Made-up mail, for the gallery and for the grey shapes iOS draws first.
    static var madeUp: WidgetSnapshot {
        let accounts = [
            Account(id: "1", name: "Gmail", short: "Gmail", letter: "G", unread: 8, color: "#8b7cff"),
            Account(id: "2", name: "Studio", short: "Studio", letter: "S", unread: 4, color: "#e8590c"),
            Account(id: "3", name: "iCloud", short: "iCloud", letter: "I", unread: 0, color: "#2f9e44"),
        ]
        func conversation(_ account: Int, _ sender: String, _ initials: String, _ tone: [String], _ subject: String, _ isUnread: Bool) -> Conversation {
            Conversation(
                id: .init(account: accounts[account].id, thread: sender), sender: sender, subject: subject,
                date: .now.addingTimeInterval(Double(-3600 * (account + 1))), isUnread: isUnread, initials: initials, tone: tone
            )
        }
        let conversations = [
            conversation(0, "Jonas Weber", "JW", ["#ffd08a", "#f07d2e"], String(localized: "Lunch on Thursday?"), true),
            conversation(1, "Aiko Tanaka", "AT", ["#ff9cc8", "#e0457f"], String(localized: "Photos from the weekend"), true),
            conversation(2, "Lena Novak", "LN", ["#9b8cff", "#5b47e0"], String(localized: "Notes from this morning"), false),
        ]
        return WidgetSnapshot(
            unread: 12, accounts: accounts, conversations: conversations,
            newest: Dictionary(uniqueKeysWithValues: conversations.map { ($0.id.account, $0.date) })
        )
    }
}
