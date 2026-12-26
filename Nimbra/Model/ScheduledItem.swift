import Foundation
import NimbraCore

/// A Send later message in the Scheduled list: one account's, or among every account's.
nonisolated struct ScheduledItem: Identifiable, Equatable, Sendable {
    /// The draft it is, in its account.
    struct ID: Hashable, Sendable {
        let account: Account.ID
        let draft: String
    }

    let account: Account.ID
    let send: ScheduledSend

    var id: ID { ID(account: account, draft: send.draftId) }
    var subject: String { send.subject }
    /// When it goes: Nimbra sends it when it next runs at or after that time.
    var date: Date { Date(milliseconds: send.atMs) }

    /// The time on its row: "6:00 PM" today, else "Fri 8:00 AM" (its group says the date).
    func time(now: Date = .now, calendar: Calendar = .current) -> String {
        calendar.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
