import SwiftUI

/// An event on the day's hours: its title, its time and, with the room, its place. Dashed
/// while it waits for an answer, struck through once refused, hatched when only that the time
/// is taken can be said.
struct EventBlock: View {
    let block: DayLayout.Block
    let height: CGFloat
    let isPast: Bool
    let open: () -> Void

    private static let corner: CGFloat = 9
    /// Lower than this, everything is on one line.
    private static let oneLine: CGFloat = 36
    /// Higher than this, there is room for the place.
    private static let roomForPlace: CGFloat = 50

    private var entry: CalendarBook.Entry { block.entry }
    private var isWaiting: Bool { !entry.isBusy && entry.event.isWaiting }
    private var isRefused: Bool { !entry.isBusy && entry.event.answer == .no }

    var body: some View {
        Button(action: open) {
            words
                .foregroundStyle(entry.isBusy ? Color.textTertiary : Color.eventText(entry.color))
                .padding(.horizontal, 8)
                .padding(.vertical, height < Self.oneLine ? 0 : 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: height < Self.oneLine ? .leading : .topLeading)
                .background { ground }
                .clipShape(.rect(cornerRadius: Self.corner))
                .overlay { border }
                .contentShape(.rect(cornerRadius: Self.corner))
        }
        .buttonStyle(.plain)
        .disabled(entry.isBusy)
        .opacity(isRefused ? 0.5 : isPast ? 0.62 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var words: some View {
        let title = Text(verbatim: entry.shownTitle).strikethrough(isRefused)
        let time = Text(verbatim: CalendarWords.time(entry.start))
        if height < Self.oneLine {
            HStack(spacing: 6) {
                title.nimbraText(.caption).layoutPriority(1)
                time.nimbraText(.caption).opacity(0.8)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                title.nimbraText(.caption).fontWeight(.semibold)
                    .lineLimit(max(1, Int(height / 18) - 1))
                time.nimbraText(.caption).lineLimit(1).opacity(0.8)
                if height > Self.roomForPlace, !entry.isBusy, !entry.event.place.isEmpty {
                    Text(verbatim: entry.event.place).nimbraText(.caption).lineLimit(1).opacity(0.8)
                }
            }
        }
    }

    @ViewBuilder
    private var ground: some View {
        if entry.isBusy {
            Hatching().stroke(Color.borderStrong, lineWidth: 1.5).background(Color.bgList)
        } else {
            Color.eventFill(entry.color)
        }
    }

    @ViewBuilder
    private var border: some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner)
        if isWaiting {
            shape.strokeBorder(Color(calendar: entry.color), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        } else if entry.isBusy {
            shape.strokeBorder(Color.borderSubtle)
        }
    }

    private var label: String {
        var parts = [entry.shownTitle, "\(CalendarWords.time(entry.start)) – \(CalendarWords.time(entry.end))"]
        if !entry.isBusy {
            if !entry.event.place.isEmpty { parts.append(entry.event.place) }
            if isWaiting { parts.append(String(localized: "Not answered")) }
            if isRefused { parts.append(String(localized: "No")) }
        }
        return parts.joined(separator: ", ")
    }
}

/// Lines across, for a time that is only known to be taken.
private struct Hatching: Shape {
    nonisolated func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX - rect.height
        while x < rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.maxY))
            path.addLine(to: CGPoint(x: x + rect.height, y: rect.minY))
            x += 9
        }
        return path
    }
}
