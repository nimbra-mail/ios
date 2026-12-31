import Foundation

/// The event in a calendar invitation (an .ics attachment, iCalendar): what Add to Calendar
/// fills the system's event sheet with, as the Mac's Add to Calendar hands the file to its
/// calendar app. Only the first event is read; nothing in it is fetched or run.
nonisolated struct CalendarInvite: Equatable, Sendable {
    var title: String
    var start: Date
    /// When it ends. For an event of whole days, the start of its last day.
    var end: Date
    var isAllDay = false
    var location: String?
    var notes: String?
    var url: URL?
    /// The same in every calendar the event is in.
    var uid = ""
    /// The time of a repeating event it is about alone (`RECURRENCE-ID`).
    var recurrence: Date?
    /// It asks for an answer (`METHOD:REQUEST`), rather than give someone's or call it off. Not
    /// when it is about one time of a repeating event and does not say which in a way that can
    /// be read: an answer would be to every time.
    var asks = false
    /// The addresses of who invites, and of everyone invited.
    var organizer: String?
    var attendees: [String] = []

    /// Whether a file is a calendar invitation, by its type or its name.
    static func isInvite(name: String, mime: String) -> Bool {
        let mime = mime.lowercased()
        return mime.hasPrefix("text/calendar") || mime == "application/ics"
            || name.lowercased().hasSuffix(".ics") || name.lowercased().hasSuffix(".ical")
    }

    /// The first event of an iCalendar file, or nil when it has none with a start.
    static func parse(_ text: String) -> CalendarInvite? {
        var properties: [(name: String, params: [String: String], value: String)] = []
        var inEvent = false
        var asks = false
        // A component inside the event (an alarm) is not the event's.
        var nested = 0
        for line in unfolded(text) {
            let upper = line.uppercased()
            if !inEvent {
                inEvent = upper == "BEGIN:VEVENT"
                if upper == "METHOD:REQUEST" { asks = true }
                continue
            }
            if upper.hasPrefix("BEGIN:") {
                nested += 1
            } else if upper.hasPrefix("END:") {
                if nested == 0 { break }
                nested -= 1
            } else if nested == 0, let property = property(line) {
                properties.append(property)
            }
        }
        func first(_ name: String) -> (params: [String: String], value: String)? {
            properties.first { $0.name == name }.map { ($0.params, $0.value) }
        }
        guard let startProperty = first("DTSTART"), let start = date(startProperty.value, params: startProperty.params) else { return nil }
        let isAllDay = start.isDate
        let days = Calendar.days
        // iCalendar's end of whole days is the day after; an event's is its last day.
        let dayBefore = { (date: Date) in days.date(byAdding: .day, value: -1, to: date) ?? date }
        var end: Date
        if let endProperty = first("DTEND"), let parsed = date(endProperty.value, params: endProperty.params), parsed.date > start.date {
            end = isAllDay ? dayBefore(parsed.date) : parsed.date
        } else if let duration = first("DURATION").flatMap({ Self.duration($0.value) }), duration > 0 {
            let count = Int(duration / (24 * 60 * 60))
            end = isAllDay ? dayBefore(days.date(byAdding: .day, value: count, to: start.date) ?? start.date) : start.date.addingTimeInterval(duration)
        } else {
            end = isAllDay ? start.date : start.date.addingTimeInterval(60 * 60)
        }
        if isAllDay { end = max(start.date, end) }
        let which = first("RECURRENCE-ID")
        let recurrence = which.flatMap { $0.params["RANGE"] == nil ? date($0.value, params: $0.params)?.date : nil }
        let text = { (name: String) in first(name).map { unescaped($0.value) }.flatMap { $0.isEmpty ? nil : $0 } }
        return CalendarInvite(
            title: text("SUMMARY") ?? "",
            start: start.date,
            end: end,
            isAllDay: isAllDay,
            location: text("LOCATION"),
            notes: text("DESCRIPTION"),
            url: first("URL").flatMap { URL(string: $0.value.trimmingCharacters(in: .whitespaces)) }.flatMap { url in
                ["http", "https"].contains(url.scheme?.lowercased() ?? "") ? url : nil
            },
            uid: text("UID") ?? "",
            recurrence: recurrence,
            asks: asks && first("STATUS")?.value.uppercased() != "CANCELLED" && (which == nil || recurrence != nil),
            organizer: first("ORGANIZER").flatMap { address($0.value) },
            attendees: properties.filter { $0.name == "ATTENDEE" }.compactMap { address($0.value) }
        )
    }

    /// The file's lines with folded ones joined (a line starting with a space or tab goes
    /// on the one before).
    private static func unfolded(_ text: String) -> [String] {
        var lines: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            if let first = raw.first, first == " " || first == "\t", !lines.isEmpty {
                lines[lines.count - 1] += raw.dropFirst()
            } else if !raw.isEmpty {
                lines.append(raw)
            }
        }
        return lines
    }

    /// `NAME;PARAM=value:VALUE`, the name and parameters' names in capitals.
    private static func property(_ line: String) -> (name: String, params: [String: String], value: String)? {
        // The value starts at the first colon outside a quoted parameter.
        var quoted = false
        var colon: String.Index?
        for index in line.indices {
            let character = line[index]
            if character == "\"" { quoted.toggle() }
            if character == ":", !quoted {
                colon = index
                break
            }
        }
        guard let colon else { return nil }
        let head = line[..<colon].split(separator: ";").map(String.init)
        guard let name = head.first?.uppercased() else { return nil }
        var params: [String: String] = [:]
        for param in head.dropFirst() {
            let parts = param.split(separator: "=", maxSplits: 1).map(String.init)
            if parts.count == 2 { params[parts[0].uppercased()] = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        }
        return (name, params, String(line[line.index(after: colon)...]))
    }

    /// A DATE (`20261214`, a whole day) or DATE-TIME: in UTC (`…Z`), in a `TZID`'s zone,
    /// else in the device's.
    private static func date(_ value: String, params: [String: String]) -> (date: Date, isDate: Bool)? {
        let value = value.trimmingCharacters(in: .whitespaces)
        let isDate = params["VALUE"]?.uppercased() == "DATE" || (value.count == 8 && value.allSatisfy(\.isNumber))
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.calendar = Calendar(identifier: .gregorian)
        if isDate {
            format.timeZone = .current
            format.dateFormat = "yyyyMMdd"
            return format.date(from: String(value.prefix(8))).map { ($0, true) }
        }
        if value.hasSuffix("Z") {
            format.timeZone = TimeZone(identifier: "UTC")
        } else {
            format.timeZone = params["TZID"].flatMap(TimeZone.init(identifier:)) ?? .current
        }
        format.dateFormat = "yyyyMMdd'T'HHmmss"
        return format.date(from: String(value.prefix(15))).map { ($0, false) }
    }

    /// The address of a `mailto:`.
    private static func address(_ value: String) -> String? {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard value.lowercased().hasPrefix("mailto:") else { return nil }
        let address = value.dropFirst("mailto:".count)
        return address.isEmpty ? nil : address.removingPercentEncoding ?? String(address)
    }

    /// A DURATION (`PT1H30M`, `P1D`, `P2W`) in seconds.
    private static func duration(_ value: String) -> TimeInterval? {
        guard let match = value.uppercased().wholeMatch(of: /([+-])?P(?:(\d+)W)?(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?/) else { return nil }
        let number = { (part: Substring?) in Double(part ?? "0") ?? 0 }
        let seconds = number(match.2) * 604_800 + number(match.3) * 86_400 + number(match.4) * 3_600
            + number(match.5) * 60 + number(match.6)
        return match.1 == "-" ? -seconds : seconds
    }

    /// A TEXT value with its escapes read: `\n` a new line, `\,` `\;` `\\` themselves.
    private static func unescaped(_ value: String) -> String {
        var result = ""
        var escaping = false
        for character in value {
            if escaping {
                result.append(character == "n" || character == "N" ? "\n" : character)
                escaping = false
            } else if character == "\\" {
                escaping = true
            } else {
                result.append(character)
            }
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
