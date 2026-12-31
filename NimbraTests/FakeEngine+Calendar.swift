import Foundation
import NimbraCore
@testable import Nimbra

/// What the calendars answer, and what they were asked.
struct FakeCalendar {
    /// What was kept, by account; what a refresh brings is `fresh`, else the same.
    var kept: [String: CalendarAgenda] = [:]
    var fresh: [String: CalendarAgenda] = [:]
    var accounts: [CalendarAccount] = []
    /// Every call that changes something.
    var calls: [String] = []
    /// Thrown by each change, and by each refresh.
    var refusal: CalendarError?
    var refreshFailure: CalendarError?
    var times: [EventTimes] = [.this]
    /// The months each refresh was asked for.
    var refreshed: [String] = []
    /// A change whose call starts so is answered once this is signalled.
    var held: [String: DispatchSemaphore] = [:]
    /// Guests the provider leaves out of what it saves.
    var uninvited: Set<String> = []
    /// What connecting answers.
    var connected: CalendarAccount?
}

nonisolated extension FakeEngine {
    private func change(_ call: String) throws {
        let held = state.withLock { state in
            state.calendar.calls.append(call)
            return state.calendar.held.first { call.hasPrefix($0.key) }?.value
        }
        held?.wait()
        try state.withLock { state in
            if let refusal = state.calendar.refusal { throw refusal }
        }
    }

    private func connect(_ call: String) throws -> CalendarAccount {
        try change(call)
        return try state.withLock { state in
            guard let account = state.calendar.connected else { throw CalendarError.Failed(message: "Nothing to connect") }
            state.calendar.accounts.append(account)
            return account
        }
    }

    func calendarAccounts() throws -> [CalendarAccount] { state.withLock { $0.calendar.accounts } }

    func beginCalendarSignIn(service: CalendarService, redirectUri: String, hint: String?) throws -> SignInRequest {
        try change("begin \(service) \(redirectUri) \(hint ?? "-")")
        return SignInRequest(id: "request", url: "https://accounts.example.com/calendar")
    }

    func finishCalendarSignIn(requestId: String, callbackUrl: String) throws -> CalendarAccount {
        try connect("finish \(requestId) \(callbackUrl)")
    }

    func cancelCalendarSignIn(requestId: String) { state.withLock { $0.calendar.calls.append("cancel \(requestId)") } }

    func addCaldavCalendar(user: String, password: String, server: String) throws -> CalendarAccount {
        try connect("caldav \(user) \(server)")
    }

    func removeCalendarAccount(accountId: String) throws {
        try change("remove \(accountId)")
        state.withLock { $0.calendar.accounts.removeAll { $0.id == accountId } }
    }

    func setCalendarShown(accountId: String, calendarId: String, shown: Bool) throws {
        try change("shown \(accountId) \(calendarId) \(shown)")
    }

    func keptEvents(from: CalendarDay, to: CalendarDay) throws -> [CalendarAgenda] {
        state.withLock { state in state.calendar.accounts.compactMap { state.calendar.kept[$0.id] } }
    }

    func refreshEvents(accountId: String, from: CalendarDay, to: CalendarDay) throws -> CalendarAgenda {
        try state.withLock { state in
            state.calendar.refreshed.append("\(accountId) \(from.year)-\(from.month) \(to.year)-\(to.month)")
            if let failure = state.calendar.refreshFailure { throw failure }
            guard let agenda = state.calendar.fresh[accountId] ?? state.calendar.kept[accountId] else { throw CalendarError.Offline }
            return agenda
        }
    }

    func createEvent(accountId: String, calendarId: String, draft: EventDraft) throws -> CalendarEvent {
        try change("create \(accountId) \(calendarId) \(draft.title)")
        var event = SampleCalendar.event("made", draft.title, in: (accountId, calendarId), start: draft.start, end: draft.end).with(draft)
        event.guests.removeAll { guest in state.withLock { $0.calendar.uninvited.contains(guest.email) } }
        return event
    }

    func updateEvent(event: CalendarEvent, draft: EventDraft, times: EventTimes) throws -> CalendarEvent {
        try change("update \(event.id) \(draft.title) \(times)")
        return event.with(draft)
    }

    func deleteEvent(event: CalendarEvent, times: EventTimes) throws { try change("delete \(event.id) \(times)") }

    func answerEvent(event: CalendarEvent, answer: EventAnswer, times: EventTimes) throws {
        try change("answer \(event.id) \(answer) \(times)")
    }

    func eventDeleteTimes(event: CalendarEvent) throws -> [EventTimes] { state.withLock { $0.calendar.times } }

    func eventUpdateTimes(event: CalendarEvent, draft: EventDraft) throws -> [EventTimes] { state.withLock { $0.calendar.times } }
}
