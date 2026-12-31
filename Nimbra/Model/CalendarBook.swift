import Foundation
import NimbraCore

/// The events of every connected account as the calendar's page shows them, day by day: one
/// that is in two calendars once, and those of a hidden calendar or of another Space as Busy.
nonisolated struct CalendarBook: Sendable {
    struct Entry: Identifiable, Equatable, Sendable {
        let event: CalendarEvent
        let start: Date
        let end: Date
        /// `0xRRGGBB`: its own colour, else its calendar's.
        let color: UInt32?
        /// Only that the time is taken can be said.
        let isBusy: Bool

        var id: EventKey { event.key }
    }

    /// Every event as it is now, whatever is shown of it: what a clash is looked for in.
    private(set) var events: [CalendarEvent] = []
    private var days: [Date: [Entry]] = [:]

    init() {}

    /// `isShown`: whether the Space shown has the calendar's account.
    init(_ agendas: [CalendarAgenda], changes: [CalendarChange], isShown: (CalendarInfo) -> Bool) {
        var calendars: [String: [String: CalendarInfo]] = [:]
        for calendar in agendas.flatMap(\.calendars) { calendars[calendar.accountId, default: [:]][calendar.id] = calendar }
        events = changes.reduce(agendas.flatMap(\.events)) { $1.applied(to: $0) }
        var entries: [Entry] = []
        for event in events {
            guard let calendar = calendars[event.accountId]?[event.calendarId] else { continue }
            let isHidden = !calendar.shown || !isShown(calendar)
            // Hidden, a colleague's calendar or one of holidays takes none of the user's time.
            if isHidden, !calendar.own || event.free || event.answer == .no || event.isAllDay { continue }
            entries.append(Entry(
                event: event, start: event.start.date, end: event.end.date, color: event.color ?? calendar.color,
                isBusy: isHidden || event.private
            ))
        }
        // In two calendars, the one to answer in, then the one that says the most.
        entries.sort { ($0.isBusy ? 1 : 0, $0.event.answer == nil ? 1 : 0) < ($1.isBusy ? 1 : 0, $1.event.answer == nil ? 1 : 0) }
        var seen: Set<Copy> = []
        entries = entries.filter { $0.event.uid.isEmpty || seen.insert(Copy(uid: $0.event.uid, start: $0.start)).inserted }
        entries.sort { ($0.start, $0.end, $0.event.id) < ($1.start, $1.end, $1.event.id) }
        for entry in entries { file(entry) }
    }

    private struct Copy: Hashable {
        let uid: String
        let start: Date
    }

    /// Files it under each of its days.
    private mutating func file(_ entry: Entry) {
        let calendar = Calendar.days
        var day = calendar.startOfDay(for: entry.start)
        var filed = 0
        repeat {
            days[day, default: []].append(entry)
            filed += 1
            guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { return }
            day = next
        } while day < entry.end && filed < 400
    }

    /// The events of a day, by their start.
    func entries(on day: Date) -> [Entry] { days[Calendar.days.startOfDay(for: day)] ?? [] }

    /// An event as it is shown, itself or as its copy in another calendar.
    func entry(_ key: EventKey) -> Entry? {
        guard let event = events.first(where: { $0.key == key }) else { return nil }
        let day = entries(on: event.start.date)
        return day.first { $0.id == key } ?? day.first { $0.event.isCopy(of: event) }
    }

    /// The events that may touch the time from `start` to `end`.
    func events(near start: Date, _ end: Date) -> [CalendarEvent] {
        let around: TimeInterval = 36 * 60 * 60
        return events.filter { $0.end.date > start.addingTimeInterval(-around) && $0.start.date < end.addingTimeInterval(around) }
    }

    /// What takes that time already, `moved` left out; those of whole days last.
    func clashes(from start: Date, to end: Date, moving moved: CalendarEvent? = nil) -> [CalendarEvent] {
        guard end > start else { return [] }
        return (try? eventClashes(events: events(near: start, end), moved: moved, stretch: TimeStretch(start, end))) ?? []
    }

    /// What is in the way of an event, when it is at an hour and still to come or answered.
    func clashes(with event: CalendarEvent) -> [CalendarEvent] {
        guard !event.isAllDay else { return [] }
        return clashes(from: event.start.date, to: event.end.date, moving: event)
    }

    /// The days another time is looked for in (`freeTimes`): two weeks, from one before the
    /// event's or from now.
    static func daysLooked(at event: CalendarEvent, after now: Date) -> ClosedRange<Date> {
        let days = Calendar.days
        let first = days.startOfDay(for: max(now, days.date(byAdding: .day, value: -7, to: event.start.date) ?? now))
        return first...(days.date(byAdding: .day, value: 15, to: first) ?? first)
    }

    /// Other times for an event, in working hours and near its own.
    func otherTimes(for event: CalendarEvent, after now: Date, count: Int) -> [TimeStretch] {
        guard !event.isAllDay else { return [] }
        let looked = Self.daysLooked(at: event, after: now)
        let near = events.filter { $0.end.date > looked.lowerBound && $0.start.date < looked.upperBound }
        let at = TimeStretch(event.start.date, event.end.date)
        return (try? freeTimes(events: near, moved: event, near: at, earliestMs: now.milliseconds, count: UInt32(count))) ?? []
    }

    /// The invitations still to answer, each series once, the next first.
    func waiting(after now: Date) -> [CalendarEvent] {
        var seen: Set<String> = []
        return events
            .filter { $0.isWaiting && $0.end.date > now }
            .sorted { $0.start.date < $1.start.date }
            .filter { seen.insert($0.series ?? ($0.uid.isEmpty ? $0.id : $0.uid)).inserted }
    }
}
