import NimbraCore
import SwiftUI

/// Whether the user is free from one time to another: what is in the way, or that nothing is,
/// which is said only once every calendar was read for that time. Reads what is missing.
struct FreeWords: View {
    @Environment(AppModel.self) private var app
    let start: Date
    let end: Date
    /// The event that is or would be there: not in its own way.
    var moving: CalendarEvent?
    /// The time whose calendars were asked for.
    @State private var asked: TimeStretch?

    private var time: TimeStretch { TimeStretch(start, end) }

    var body: some View {
        line
            .nimbraText(.subheadMedium)
            .fixedSize(horizontal: false, vertical: true)
            .task(id: time) {
                await app.learnCalendar(start, end)
                if !Task.isCancelled { asked = time }
            }
    }

    @ViewBuilder
    private var line: some View {
        if let clash = app.calendar.book.clashes(from: start, to: end, moving: moving).first {
            Text(verbatim: Self.conflict(with: clash, in: app.calendar.book)).foregroundStyle(Color.accentRose)
        } else if app.knowsCalendar(start, end) {
            Text("You’re free then").foregroundStyle(Color.accentMint)
        } else if asked == time {
            Text("Not all your calendars could be read for that day.").foregroundStyle(Color.accentAmber)
        } else {
            Text("Checking…").foregroundStyle(Color.textTertiary)
        }
    }

    /// "Conflict with Lunch, 13:00"; one of a hidden calendar is only Busy.
    private static func conflict(with event: CalendarEvent, in book: CalendarBook) -> String {
        let title = book.entry(event.key).map(\.shownTitle) ?? String(localized: "Busy")
        let conflict = String(localized: "Conflict with \(title)")
        return event.isAllDay ? conflict : "\(conflict), \(CalendarWords.time(event.start.date))"
    }
}
