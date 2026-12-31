import Foundation
import NimbraCore
import Synchronization

/// The sample's calendars, answered as the engine does (`SampleCalendar`).
nonisolated extension SampleEngine {
    func calendarAccounts() throws(CalendarError) -> [CalendarAccount] { calendarBook.withLock { $0.accounts } }

    func beginCalendarSignIn(service: CalendarService, redirectUri: String, hint: String?) throws(CalendarError) -> SignInRequest {
        throw .NotSetUp
    }

    func finishCalendarSignIn(requestId: String, callbackUrl: String) throws(CalendarError) -> CalendarAccount { throw .NotSetUp }

    func cancelCalendarSignIn(requestId: String) {}

    /// Any password connects the sample's calendars of the address.
    func addCaldavCalendar(user: String, password: String, server: String) throws(CalendarError) -> CalendarAccount {
        if offline { throw .Offline }
        return try calendarBook.withLock { book throws(CalendarError) in
            guard let account = SampleCalendar.accounts.first(where: { $0.email == user }) else { throw .NoServer }
            if !book.accounts.contains(account) { book.accounts.append(account) }
            return account
        }
    }

    func removeCalendarAccount(accountId: String) throws(CalendarError) {
        calendarBook.withLock { $0.accounts.removeAll { $0.id == accountId } }
    }

    func setCalendarShown(accountId: String, calendarId: String, shown: Bool) throws(CalendarError) {
        calendarBook.withLock { book in
            guard let index = book.calendars.firstIndex(where: { $0.accountId == accountId && $0.id == calendarId }) else { return }
            book.calendars[index].shown = shown
        }
    }

    func keptEvents(from: CalendarDay, to: CalendarDay) throws(CalendarError) -> [CalendarAgenda] {
        calendarBook.withLock { book in book.accounts.map { book.agenda($0.id, from: from, to: to) } }
    }

    func refreshEvents(accountId: String, from: CalendarDay, to: CalendarDay) throws(CalendarError) -> CalendarAgenda {
        if offline { throw .Offline }
        return calendarBook.withLock { $0.agenda(accountId, from: from, to: to) }
    }

    func createEvent(accountId: String, calendarId: String, draft: EventDraft) throws(CalendarError) -> CalendarEvent {
        if offline { throw .Offline }
        return calendarBook.withLock { book in
            var event = SampleCalendar.event(draft.key, draft.title, in: (accountId, calendarId), start: draft.start, end: draft.end)
            event = event.with(draft)
            book.events.append(event)
            return event
        }
    }

    func updateEvent(event: CalendarEvent, draft: EventDraft, times: EventTimes) throws(CalendarError) -> CalendarEvent {
        if offline { throw .Offline }
        return try calendarBook.withLock { book throws(CalendarError) in
            guard let index = book.events.firstIndex(where: { $0.key == event.key }) else { throw .Gone }
            book.events[index] = book.events[index].with(draft)
            return book.events[index]
        }
    }

    func deleteEvent(event: CalendarEvent, times: EventTimes) throws(CalendarError) {
        if offline { throw .Offline }
        calendarBook.withLock { book in
            book.events.removeAll { $0.key == event.key || (times == .all && $0.series != nil && $0.series == event.series) }
        }
    }

    func answerEvent(event: CalendarEvent, answer: EventAnswer, times: EventTimes) throws(CalendarError) {
        if offline { throw .Offline }
        calendarBook.withLock { book in
            for index in book.events.indices where book.events[index].key == event.key { book.events[index].answer = answer }
        }
    }

    func eventDeleteTimes(event: CalendarEvent) throws(CalendarError) -> [EventTimes] {
        event.series == nil ? [.this] : [.this, .following, .all]
    }

    func eventUpdateTimes(event: CalendarEvent, draft: EventDraft) throws(CalendarError) -> [EventTimes] {
        event.series == nil ? [.this] : [.this, .following, .all]
    }
}
