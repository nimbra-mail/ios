import UIKit

/// Files the sample engine hands out in place of downloads: drawn here, never fetched.
nonisolated enum SampleFiles {
    /// A one-page PDF with the file's name on it.
    static func pdf(title: String) -> Data {
        let page = CGRect(x: 0, y: 0, width: 612, height: 792)
        return UIGraphicsPDFRenderer(bounds: page).pdfData { context in
            context.beginPage()
            let text = NSAttributedString(string: title, attributes: [.font: UIFont.systemFont(ofSize: 28, weight: .semibold)])
            text.draw(at: CGPoint(x: 56, y: 72))
        }
    }

    /// A wide picture in the brand's colours, as a PNG.
    static func picture() -> Data {
        let size = CGSize(width: 520, height: 120)
        return UIGraphicsImageRenderer(size: size).pngData { context in
            let colors = [UIColor(resource: rose).cgColor, UIColor(resource: sky).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
                context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
            }
        }
    }

    // The asset catalog's colours by name: the generated `.accentRose` and `.accentSky`
    // belong to the main actor, and the sample engine draws on its own threads.
    private static let rose = ColorResource(name: "AccentRose", bundle: .main)
    private static let sky = ColorResource(name: "AccentSky", bundle: .main)

    /// A calendar invitation (iCalendar) for an event of two hours, the next day at 8 PM
    /// after `date`, as a sample .ics attachment.
    static func ics(title: String, at date: Date, calendar: Calendar = .current) -> Data {
        let day = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        let start = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day) ?? day
        let end = start.addingTimeInterval(2 * 60 * 60)
        let stamp = { (date: Date) in
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = TimeZone(identifier: "UTC")
            format.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
            return format.string(from: date)
        }
        let lines = [
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Nimbra//Sample//EN", "METHOD:REQUEST",
            "BEGIN:VEVENT", "UID:offsite-dinner@nimbra.sample", "DTSTAMP:\(stamp(date))",
            "DTSTART:\(stamp(start))", "DTEND:\(stamp(end))", "SUMMARY:\(title)",
            "LOCATION:Alfama, Lisbon", "DESCRIPTION:Dinner at eight for the whole team.",
            "ORGANIZER;CN=Ana Petrović:mailto:ana@northwind.studio",
            "END:VEVENT", "END:VCALENDAR",
        ]
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }
}
