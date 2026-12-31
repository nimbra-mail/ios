import NimbraCore
import SwiftUI

/// Whether the user is free for an event: what is in its way, that nothing is, or the other
/// time already asked for.
struct FreeLine: View {
    @Environment(AppModel.self) private var app
    let event: CalendarEvent

    var body: some View {
        if let asked = app.calendar.askedFor[event.uid] {
            Text(verbatim: String(localized: "Asked to move to \(CalendarWords.shortDay(asked) + ", " + CalendarWords.time(asked))"))
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.accentAmber)
                .fixedSize(horizontal: false, vertical: true)
        } else if !event.isAllDay {
            FreeWords(start: event.start.date, end: event.end.date, moving: event)
        }
    }
}
