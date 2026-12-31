import Foundation
import NimbraCore

/// Days and times as the calendar says them, in the app's language and this iPhone's hours.
nonisolated enum CalendarWords {
    /// "11:00", "11:00 AM".
    static func time(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }

    /// "Tuesday, December 22".
    static func day(_ date: Date) -> String { date.formatted(.dateTime.weekday(.wide).day().month(.wide)) }

    /// The same, to start a line: "Mardi 22 décembre".
    static func dayTitle(_ date: Date) -> String { capitalised(day(date)) }

    /// "Tue 22".
    static func shortDay(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day()) }

    /// Today or tomorrow with its date, else the whole day.
    static func underMonth(_ day: Date, today: Date) -> String {
        switch Calendar.days.dateComponents([.day], from: today, to: day).day {
        case 0: String(localized: "Today") + ", " + shortDay(day)
        case 1: String(localized: "Tomorrow") + ", " + shortDay(day)
        default: dayTitle(day)
        }
    }

    /// "December", with the year when it is not this one.
    static func month(_ date: Date, today: Date) -> String {
        let isThisYear = Calendar.days.isDate(date, equalTo: today, toGranularity: .year)
        return capitalised(date.formatted(isThisYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year()))
    }

    /// The hour beside its line: "11:00", or "11 AM" where hours are counted to twelve.
    static func hour(_ date: Date) -> String {
        date.formatted(countsToTwelve ? .dateTime.hour() : .dateTime.hour().minute())
    }

    static let countsToTwelve = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true

    /// "Tuesday, December 22, 11:00 – 12:00", or the days alone for an event of whole days.
    static func when(_ event: CalendarEvent) -> String {
        let start = event.start.date
        let end = event.end.date
        if event.isAllDay {
            let last = Calendar.days.date(byAdding: .day, value: -1, to: end) ?? start
            let days = last > start ? "\(dayTitle(start)) – \(day(last))" : dayTitle(start)
            return CalendarWords.allDay(days)
        }
        if Calendar.days.isDate(start, inSameDayAs: end) || end <= start { return "\(dayTitle(start)), \(time(start)) – \(time(end))" }
        return "\(dayTitle(start)), \(time(start)) – \(day(end)), \(time(end))"
    }

    /// "Tuesday, December 22, all day".
    static func allDay(_ days: String) -> String {
        let words = String(localized: "All day")
        return "\(days), \(words.prefix(1).lowercased() + words.dropFirst())"
    }

    /// "30 min", "1 hr, 30 min".
    static func length(minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }

    fileprivate static func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}

nonisolated extension CalendarError {
    /// Why a calendar could not be read or connected.
    var words: String {
        switch self {
        case .SignedOut: String(localized: "This calendar is signed out. Sign in again to see what is new.")
        case .Offline: String(localized: "Offline. Showing the calendar as it was.")
        case .Busy: String(localized: "Its provider asked Nimbra to slow down. It is read again in a few minutes.")
        case .NotSetUp: String(localized: "This build of Nimbra cannot sign in to that calendar yet.")
        case .Unticked: String(localized: "The calendar was not allowed. Try again, and tick every box on the page.")
        case .NoAddress: String(localized: "Type your email address, or a user name and its server.")
        case .NoServer: String(localized: "No calendar was found there. Type the CalDAV server your provider gives.")
        case .Elsewhere(let server): String(localized: "These calendars are at \(server). If that is your provider, connect again. Nothing was sent there yet.")
        case .WrongPassword: String(localized: "The server did not accept this name and password. Many providers want an app password, made in your account’s security settings.")
        case .NotAllowed, .SignInAgain, .Gone, .Changed, .Unsure, .Twice, .TakenBack: changeWords
        case .Failed: String(localized: "This calendar could not be read. Showing it as it was.")
        }
    }

    /// The same for a password that was just typed.
    var signInWords: String {
        switch self {
        case .Offline: String(localized: "No answer from the server. Check its name and your connection.")
        case .Failed, .Busy: String(localized: "The calendar could not be connected. Try again.")
        default: words
        }
    }

    /// Why a change was not made.
    var changeWords: String {
        switch self {
        case .Gone: String(localized: "That event is no longer on the calendar.")
        case .Changed: String(localized: "That event changed in the meantime. Look at it again, then make your change.")
        case .NotAllowed: String(localized: "That calendar does not let you change this.")
        case .Offline: String(localized: "Offline: the calendar was not changed.")
        case .Unsure: String(localized: "The calendar did not say whether it took the change. It is being read again.")
        case .Twice: String(localized: "The change may be only half done: this event may be there twice from that day on. Look at the calendar, and delete the one too many.")
        case .TakenBack: String(localized: "The series could not be split, and is as it was. Its guests may have been invited, then told it is cancelled.")
        case .SignedOut, .SignInAgain: String(localized: "Signed out: the calendar was not changed. Sign in again first.")
        case .Busy: String(localized: "The calendar takes no more changes for now. Try again in a few minutes.")
        case .Unticked, .NotSetUp, .NoAddress, .NoServer, .Elsewhere, .WrongPassword, .Failed:
            String(localized: "The calendar did not take the change. Try again.")
        }
    }
}

nonisolated extension CalendarInvite {
    /// As `CalendarWords.when`, of what the email says.
    var when: String {
        if isAllDay {
            let days = end > start ? "\(CalendarWords.dayTitle(start)) – \(CalendarWords.day(end))" : CalendarWords.dayTitle(start)
            return CalendarWords.allDay(days)
        }
        let last = Calendar.days.isDate(start, inSameDayAs: end) ? "" : "\(CalendarWords.day(end)), "
        return "\(CalendarWords.dayTitle(start)), \(CalendarWords.time(start)) – \(last)\(CalendarWords.time(end))"
    }
}
