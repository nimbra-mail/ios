import Foundation
import NimbraCore

/// What the app knows of the calendars and shows of them (`AppModel+Calendar`).
struct CalendarState {
    /// The accounts connected, once read.
    var accounts: [CalendarAccount] = []
    var isRead = false
    /// What is known of each, by its id.
    var agendas: [String: CalendarAgenda] = [:]
    /// Changes made here that their provider does not have yet, in their order.
    var changes: [CalendarChange] = []
    /// Those being handed over, each after what came before it to the same event.
    var sending: [CalendarChange.ID: Task<Void, Never>] = [:]
    /// Accounts whose provider took a change since they were read.
    var changed: Set<String> = []
    /// All of it as it is shown, arranged again whenever something of it changes.
    var book = CalendarBook()

    // MARK: The page

    /// The calendar is shown in place of the mail.
    var isOpen = false
    /// The day shown, its first moment.
    var day = Calendar.days.startOfDay(for: .now)
    /// The time to have in sight; nil: the next event's.
    var focus: Date?
    /// Counts the times the page is asked to go somewhere, so asking for the day shown does too.
    var jumps = 0
    /// The Space whose events show; nil: every one's. The mail's stays as it is.
    var space: String?
    /// The invitation the day was opened for, from its email: the bar answers it.
    var invitation: EventKey?

    // MARK: Reading

    /// The months read, from the first day of one to the last of another.
    var span: ClosedRange<Date>?
    /// The reading of each account under way.
    var reads: [String: Task<CalendarReading, Never>] = [:]
    /// Why an account's last reading failed.
    var troubles: [String: CalendarError] = [:]
    /// When each was last read whole.
    var readAt: [String: Date] = [:]
    /// Counts what makes an answer on its way out of date.
    var revisions: [String: Int] = [:]
    var isConnecting = false
    /// Another time asked for by email, by the event's `uid`.
    var askedFor: [String: Date] = [:]

    var calendars: [CalendarInfo] { accounts.flatMap { agendas[$0.id]?.calendars ?? [] } }

    func calendar(of event: CalendarEvent) -> CalendarInfo? {
        agendas[event.accountId]?.calendars.first { $0.id == event.calendarId }
    }

    /// Something can be shown: every account was read, or kept from the last time.
    var isKnown: Bool { accounts.allSatisfy { agendas[$0.id]?.calendars.isEmpty == false || troubles[$0.id] != nil } }
}
