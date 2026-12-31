import Foundation
import NimbraCore
@testable import Nimbra

/// Events and calendars for the calendar's tests, on Tuesday 15 December 2026.
nonisolated enum CalendarFixture {
    static let today = day(15)
    static let google = CalendarAccount(id: "c1", service: .google, email: "me@example.com", server: nil)

    static func day(_ day: Int, month: Int = 12) -> Date {
        Calendar.days.date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    static func at(_ hour: Double, on day: Date = today) -> Date { day.addingTimeInterval(hour * 60 * 60) }

    static func event(_ id: String, _ start: Double, _ end: Double, on day: Date = today, in calendar: (String, String) = ("c1", "own")) -> CalendarEvent {
        SampleCalendar.event(id, id, in: calendar, start: EventTime(at: at(start, on: day)), end: EventTime(at: at(end, on: day)))
    }

    /// One that Ana Petrović invites to, still to answer.
    static func invitation(_ id: String, _ start: Double, _ end: Double, on day: Date = today) -> CalendarEvent {
        var event = event(id, start, end, on: day)
        event.organizer = EventGuest(email: "ana@example.com", name: "Ana Petrović", answer: .yes, optional: false, unreached: false)
        event.mine = false
        event.canChange = false
        event.answer = .waiting
        return event
    }

    static func calendar(_ id: String = "own", account: String = "c1", shown: Bool = true, own: Bool = true) -> CalendarInfo {
        CalendarInfo(
            id: id, accountId: account, name: id, color: 0x4285F4, writable: true, primary: true, shown: shown, video: true, own: own,
            answers: true, invites: true
        )
    }

    static func agenda(_ events: [CalendarEvent], account: String = "c1", calendars: [CalendarInfo]? = nil, months: ClosedRange<Date> = day(1, month: 11)...day(80)) -> CalendarAgenda {
        CalendarAgenda(accountId: account, calendars: calendars ?? [calendar(account: account)], events: events, knownMonths: CalendarDay.months(months.lowerBound, months.upperBound), isWhole: true)
    }

    static func book(_ events: [CalendarEvent], calendars: [CalendarInfo]? = nil, changes: [CalendarChange] = []) -> CalendarBook {
        CalendarBook([agenda(events, calendars: calendars)], changes: changes) { _ in true }
    }
}
