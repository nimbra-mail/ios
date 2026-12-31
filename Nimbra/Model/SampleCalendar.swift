import Foundation
import NimbraCore

/// The sample's two calendar accounts and their events, around today: the invitation of the
/// sample mail's .ics among them, over another dinner. `-Calendar none` starts with none
/// connected.
nonisolated struct SampleCalendar {
    var accounts = DemoLaunch.string("Calendar") == "none" ? [] : SampleCalendar.accounts
    var calendars = SampleCalendar.calendars
    var events = SampleCalendar.events()

    func agenda(_ account: String, from: CalendarDay, to: CalendarDay) -> CalendarAgenda {
        CalendarAgenda(
            accountId: account, calendars: calendars.filter { $0.accountId == account },
            events: events.filter { $0.accountId == account }, knownMonths: CalendarDay.months(from.date, to.date), isWhole: true
        )
    }

    static let accounts = [
        CalendarAccount(id: "calendar-work", service: .google, email: "luan@riangle.com", server: nil),
        CalendarAccount(id: "calendar-personal", service: .calDav, email: "luan@example.com", server: "https://caldav.example.com/luan/"),
    ]

    private static let work = (accounts[0].id, "work")
    private static let team = (accounts[0].id, "team")
    private static let home = (accounts[1].id, "home")
    private static let sport = (accounts[1].id, "sport")

    private static let calendars = [
        calendar(work, "Luan Gjokaj", 0x4285F4, primary: true),
        calendar(team, "Launch", 0x8E63CE),
        calendar(home, "Home", 0x34A853, primary: true),
        calendar(sport, "Sport", 0xF29900),
    ]

    private static func calendar(_ place: (String, String), _ name: String, _ color: UInt32, primary: Bool = false) -> CalendarInfo {
        CalendarInfo(
            id: place.1, accountId: place.0, name: name, color: color, writable: true, primary: primary, shown: true,
            video: place.0 == accounts[0].id, own: true, answers: true, invites: true
        )
    }

    // MARK: Events

    static func events(now: Date = .now) -> [CalendarEvent] {
        let days = Calendar.days
        let today = days.startOfDay(for: now)
        let at = { (day: Int, hour: Int, minute: Int) -> EventTime in
            let date = days.date(byAdding: .day, value: day, to: today) ?? today
            return EventTime(at: days.date(bySettingHour: hour, minute: minute, second: 0, of: date) ?? date)
        }
        let whole = { (day: Int) in EventTime.day(day: CalendarDay(days.date(byAdding: .day, value: day, to: today) ?? today)) }
        var events: [CalendarEvent] = []
        // MARK: Every weekday
        for day in -14...35 {
            let date = days.date(byAdding: .day, value: day, to: today) ?? today
            guard !days.isDateInWeekend(date) else { continue }
            var standup = event("standup-\(day)", "Stand-up", in: team, start: at(day, 9, 30), end: at(day, 9, 45))
            standup.series = "standup"
            standup.original = standup.start
            standup.join = "https://meet.google.com/abc-defg-hij"
            events.append(standup)
        }
        // MARK: Today
        var review = event("review", "Design review", in: work, start: at(0, 11, 0), end: at(0, 12, 0))
        review.guests = [guest(SampleData.mira, .yes), guest(SampleData.jonah, .maybe)]
        review.join = "https://meet.google.com/klm-nopq-rst"
        review.notes = "Bring the new onboarding screens."
        events.append(review)
        events.append(event("lunch", "Lunch with Jordan", in: home, start: at(0, 12, 30), end: at(0, 13, 30), place: "Café da Garagem"))
        var launch = event("launch", "Launch plan", in: work, start: at(0, 15, 0), end: at(0, 16, 0))
        launch = invited(launch, by: SampleData.mira, .waiting)
        launch.join = "https://meet.google.com/uvw-xyza-bcd"
        events.append(launch)
        events.append(event("call", "Call with the printer", in: work, start: at(0, 15, 30), end: at(0, 16, 0)))
        events.append(event("climbing", "Climbing", in: sport, start: at(0, 18, 30), end: at(0, 20, 0), place: "Vertigo Lisbon"))
        // MARK: Tomorrow
        events.append(event("offsite", "Team offsite", in: team, start: whole(1), end: whole(3)))
        events.append(event("notes", "Release notes", in: work, start: at(1, 10, 0), end: at(1, 11, 30)))
        events.append(event("dinner", "Dinner with Joana", in: home, start: at(1, 19, 30), end: at(1, 21, 0), place: "Tasca do Chico"))
        var offsite = event("offsite-dinner", "Offsite dinner", in: work, start: at(1, 20, 0), end: at(1, 22, 0), place: "Alfama, Lisbon")
        offsite = invited(offsite, by: SampleData.ana, .waiting)
        offsite.uid = "offsite-dinner@nimbra.sample"
        offsite.notes = "Dinner at eight for the whole team."
        offsite.guests += [guest(SampleData.mira, .yes), guest(SampleData.noor, .waiting)]
        events.append(offsite)
        // MARK: Later
        events.append(event("dentist", "Dentist", in: home, start: at(3, 9, 0), end: at(3, 9, 45)))
        events.append(invited(event("budget", "Budget", in: work, start: at(4, 14, 0), end: at(4, 15, 0)), by: SampleData.elena, .no))
        events.append(event("run", "Long run", in: sport, start: at(6, 8, 0), end: at(6, 9, 30)))
        return events
    }

    static func event(
        _ id: String, _ title: String, in calendar: (String, String), start: EventTime, end: EventTime, place: String = ""
    ) -> CalendarEvent {
        CalendarEvent(
            id: id, accountId: calendar.0, calendarId: calendar.1, uid: "\(id)@nimbra.sample", series: nil, original: nil, changedAlone: false,
            title: title, start: start, end: end, place: place, notes: "", join: nil, page: nil, organizer: nil, madeBy: nil, guests: [],
            mine: true, canChange: true, answer: nil, free: false, private: false, markedPrivate: false, canSetFree: true, canSetPrivate: true,
            reminder: nil, color: nil
        )
    }

    private static func invited(_ event: CalendarEvent, by person: Person, _ answer: EventAnswer) -> CalendarEvent {
        var event = event
        event.organizer = guest(person, .yes)
        event.guests = [guest(person, .yes)]
        event.mine = false
        event.canChange = false
        event.answer = answer
        return event
    }

    private static func guest(_ person: Person, _ answer: EventAnswer) -> EventGuest {
        EventGuest(email: person.email, name: person.name, answer: answer, optional: false, unreached: false)
    }
}
