import Foundation
import NimbraCore

nonisolated extension Calendar {
    /// The days of the calendar's page: Gregorian, as the providers', in this iPhone's time
    /// zone, their weeks from Monday.
    static var days: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = .current
        calendar.firstWeekday = 2
        return calendar
    }
}

nonisolated extension CalendarDay {
    init(_ date: Date) {
        let parts = Calendar.days.dateComponents([.year, .month, .day], from: date)
        self.init(year: Int32(parts.year ?? 2001), month: UInt32(parts.month ?? 1), day: UInt32(parts.day ?? 1))
    }

    /// The first day of every month from one date's to another's.
    static func months(_ from: Date, _ to: Date) -> [CalendarDay] {
        let days = Calendar.days
        var months: [CalendarDay] = []
        var month = days.dateInterval(of: .month, for: from)?.start
        while let first = month, first <= to || months.isEmpty, months.count < 14 {
            months.append(CalendarDay(first))
            month = days.date(byAdding: .month, value: 1, to: first)
        }
        return months
    }

    /// Its first moment here.
    var date: Date {
        Calendar.days.date(from: DateComponents(year: Int(year), month: Int(month), day: Int(day))) ?? .distantPast
    }
}

nonisolated extension EventTime {
    init(at date: Date) { self = .at(ms: date.milliseconds) }

    /// A whole day's is its first moment here.
    var date: Date {
        switch self {
        case .at(let ms): Date(milliseconds: ms)
        case .day(let day): day.date
        }
    }

    var isDay: Bool {
        if case .day = self { true } else { false }
    }
}

nonisolated extension TimeStretch {
    init(_ start: Date, _ end: Date) { self.init(startMs: start.milliseconds, endMs: end.milliseconds) }

    var start: Date { Date(milliseconds: startMs) }
    var end: Date { Date(milliseconds: endMs) }
}

nonisolated extension CalendarAgenda {
    /// What was just read of the months from one date's to another's, with what was known of
    /// the others.
    func over(_ old: CalendarAgenda?, from: Date, to: Date) -> CalendarAgenda {
        let days = Calendar.days
        guard let old, let start = days.dateInterval(of: .month, for: from)?.start, let end = days.dateInterval(of: .month, for: to)?.end else { return self }
        var agenda = self
        let read = Set(events.map(\.key))
        agenda.events += old.events.filter { ($0.end.date <= start || $0.start.date >= end) && !read.contains($0.key) }
        agenda.knownMonths += old.knownMonths.filter { ($0.date < start || $0.date >= end) && !knownMonths.contains($0) }
        return agenda
    }

    func knows(_ from: Date, _ to: Date) -> Bool { CalendarDay.months(from, to).allSatisfy(knownMonths.contains) }
}

/// Which event it is: a provider's ids are its account's and its calendar's.
nonisolated struct EventKey: Hashable, Sendable {
    let account: String
    let calendar: String
    let event: String
}

nonisolated extension CalendarEvent {
    var key: EventKey { EventKey(account: accountId, calendar: calendarId, event: id) }
    var isAllDay: Bool { start.isDay }

    /// Someone invited the user, who has not answered.
    var isWaiting: Bool { answer == .waiting && !mine }

    /// Who to answer or to ask for another time; nobody for an event of the user's own.
    var host: EventGuest? { mine ? nil : organizer }

    /// The same event, in whichever calendars it is.
    func isCopy(of other: CalendarEvent) -> Bool {
        key == other.key || (!uid.isEmpty && uid == other.uid && start == other.start)
    }

    func with(answer: EventAnswer) -> CalendarEvent {
        var event = self
        event.answer = answer
        return event
    }

    /// As a draft would leave it, until its provider says.
    func with(_ draft: EventDraft) -> CalendarEvent {
        var event = self
        event.title = draft.title
        event.start = draft.start
        event.end = draft.end
        event.place = draft.place
        event.notes = draft.notes
        event.guests = draft.guests
        event.reminder = draft.reminder
        event.free = draft.free
        event.markedPrivate = draft.markedPrivate
        return event
    }

    /// It as a draft, to change.
    var draft: EventDraft {
        EventDraft(
            key: "", title: title, start: start, end: end, place: place, notes: notes, guests: guests,
            reminder: reminder, free: free, markedPrivate: markedPrivate, video: false
        )
    }
}
