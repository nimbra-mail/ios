import Foundation

/// How a date reads in the app's lists and threads.
nonisolated enum MailDate {
    /// A thread's date in a row: the time today, "Yesterday", the weekday this week, else
    /// the day and month, with the year for mail from an earlier year.
    static func short(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(time(calendar))
        }
        if calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: -1, to: now) ?? now) {
            return String(localized: "Yesterday")
        }
        if let days = calendar.dateComponents([.day], from: date, to: now).day, days < 7 {
            return date.formatted(style(calendar).weekday(.abbreviated))
        }
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(style(calendar).day().month(.abbreviated))
        }
        return date.formatted(style(calendar).day().month(.abbreviated).year())
    }

    /// When a message of a thread came, as the Mac's reader shows it: "9:41 PM" today,
    /// "Fri, Nov 21, 9:41 PM" this year, "Fri, Nov 21, 2025, 9:41 PM" before. Every
    /// message of a conversation shows its time, so two from one day never look alike.
    static func sent(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) {
            return date.formatted(time(calendar))
        }
        let day = style(calendar).weekday(.abbreviated).day().month(.abbreviated).hour().minute()
        if calendar.isDate(date, equalTo: now, toGranularity: .year) {
            return date.formatted(day)
        }
        return date.formatted(day.year())
    }

    private static func style(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
    }

    private static func time(_ calendar: Calendar) -> Date.FormatStyle {
        Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone)
    }
}
