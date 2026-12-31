import SwiftUI

/// The day's events without hours, over them.
struct AllDayRow: View {
    let entries: [CalendarBook.Entry]
    let open: (CalendarBook.Entry) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(entries) { entry in
                    Button { open(entry) } label: {
                        Text(verbatim: entry.shownTitle)
                            .nimbraText(.footnote)
                            .lineLimit(1)
                            .foregroundStyle(Color.eventText(entry.color))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 28)
                            .background(Color.eventFill(entry.color), in: .rect(cornerRadius: 8))
                            // A finger's height, over the row's own.
                            .padding(.vertical, 8)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .disabled(entry.isBusy)
                    .accessibilityHint(Text("All day"))
                }
            }
            .padding(.horizontal, FloatingChrome.margin)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
    }
}

extension CalendarBook.Entry {
    /// Its title, or that the time is taken.
    var shownTitle: String { isBusy ? String(localized: "Busy") : AppModel.eventTitle(event.title) }
}

extension Color {
    /// An event's block: its calendar's colour, light on the page.
    static func eventFill(_ color: UInt32?) -> Color { .bgList.mix(with: Color(calendar: color), by: 0.17) }

    /// Its words: the same colour, near enough to the text's to be read.
    static func eventText(_ color: UInt32?) -> Color { .textPrimary.mix(with: Color(calendar: color), by: 0.45) }
}
