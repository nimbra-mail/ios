import Foundation
import NimbraCore

/// A change to the calendars that was just made here: shown at once, and handed to the
/// provider when its undo time is over, as a message is (`AppModel+CalendarChanges`). Its
/// guests hear of it only then.
nonisolated struct CalendarChange: Identifiable, Sendable {
    enum Kind: Sendable {
        case create(EventDraft, in: CalendarInfo)
        case update(CalendarEvent, EventDraft, EventTimes)
        case delete(CalendarEvent, EventTimes)
        case answer(CalendarEvent, EventAnswer, EventTimes)
    }

    let id = UUID()
    let kind: Kind
    /// The provider was asked: too late to undo.
    var isSending = false

    var account: String {
        switch kind {
        case .create(_, let calendar): calendar.accountId
        case .update(let event, _, _), .delete(let event, _), .answer(let event, _, _): event.accountId
        }
    }

    /// The event changed; none yet for a new one.
    var event: CalendarEvent? {
        switch kind {
        case .create: nil
        case .update(let event, _, _), .delete(let event, _), .answer(let event, _, _): event
        }
    }

    var draft: EventDraft? {
        switch kind {
        case .create(let draft, _), .update(_, let draft, _): draft
        case .delete, .answer: nil
        }
    }

    /// The events as they are with it.
    func applied(to events: [CalendarEvent]) -> [CalendarEvent] {
        switch kind {
        case .create(let draft, let calendar):
            return events + [Self.made(draft, in: calendar)]
        case .delete(let event, let times):
            return events.filter { !Self.means($0, event, times) }
        case .answer(let event, let answer, let times):
            return events.map { Self.means($0, event, times) ? $0.with(answer: answer) : $0 }
        case .update(let event, let draft, let times):
            return events.map { other in
                guard Self.means(other, event, times) else { return other }
                var changed = other.with(draft)
                // The others of the series keep their own days.
                if other.key != event.key {
                    let isMoved = (draft.start != event.start || draft.end != event.end) && other.isAllDay == event.isAllDay
                    changed.start = isMoved ? Self.moved(draft.start, from: event, to: other) : other.start
                    changed.end = isMoved ? Self.moved(draft.end, from: event, to: other) : other.end
                }
                return changed
            }
        }
    }

    /// Whether a change to these `times` of `event` is one to `other` too.
    private static func means(_ other: CalendarEvent, _ event: CalendarEvent, _ times: EventTimes) -> Bool {
        if other.key == event.key { return true }
        guard times != .this, let series = event.series, other.series == series, other.accountId == event.accountId,
              other.calendarId == event.calendarId else { return false }
        // A time that was moved by itself is where it was in the series.
        return times == .all || (other.original ?? other.start).date >= (event.original ?? event.start).date
    }

    /// Where a time given to `event` falls for another of its series: as many days from its own,
    /// at the same hour of the day, whatever daylight saving does between them.
    private static func moved(_ time: EventTime, from event: CalendarEvent, to other: CalendarEvent) -> EventTime {
        let days = Calendar.days
        let count = days.dateComponents([.day], from: days.startOfDay(for: event.start.date), to: days.startOfDay(for: time.date)).day ?? 0
        let day = days.date(byAdding: .day, value: count, to: days.startOfDay(for: other.start.date)) ?? other.start.date
        guard !time.isDay else { return .day(day: CalendarDay(day)) }
        let hour = days.dateComponents([.hour, .minute, .second], from: time.date)
        return EventTime(at: days.date(bySettingHour: hour.hour ?? 0, minute: hour.minute ?? 0, second: hour.second ?? 0, of: day) ?? day)
    }

    /// Whether it is to the same event as another change, or to its series: one has to wait
    /// for the other.
    func touches(_ other: CalendarChange) -> Bool {
        guard let event, let its = other.event else { return false }
        if event.isCopy(of: its) || (!event.uid.isEmpty && event.uid == its.uid) { return true }
        return event.series != nil && event.series == its.series && account == other.account
    }

    /// A new event before its provider has it: it can be looked at, not changed yet.
    private static func made(_ draft: EventDraft, in calendar: CalendarInfo) -> CalendarEvent {
        CalendarEvent(
            id: draft.key, accountId: calendar.accountId, calendarId: calendar.id, uid: draft.key, series: nil, original: nil,
            changedAlone: false, title: draft.title, start: draft.start, end: draft.end, place: draft.place, notes: draft.notes,
            join: nil, page: nil, organizer: nil, madeBy: nil, guests: draft.guests, mine: true, canChange: false, answer: nil,
            free: draft.free, private: false, markedPrivate: draft.markedPrivate, canSetFree: false, canSetPrivate: false,
            reminder: draft.reminder, color: nil
        )
    }
}
