import Foundation
import NimbraCore

/// The sheets over the calendar's page, one at a time.
enum CalendarSheet: Identifiable {
    case event(EventKey)
    /// A new event, from then.
    case new(Date)
    case edit(CalendarEvent)
    case otherTimes(CalendarEvent)
    case calendars

    var id: String {
        switch self {
        case .event(let key): "event \(key.account) \(key.calendar) \(key.event)"
        case .new(let start): "new \(start)"
        case .edit(let event): "edit \(event.id)"
        case .otherTimes(let event): "times \(event.id)"
        case .calendars: "calendars"
        }
    }
}
