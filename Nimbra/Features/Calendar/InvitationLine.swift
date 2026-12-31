import NimbraCore
import SwiftUI

/// The invitation the day was opened for, over its hours: what, when and whether it fits.
struct InvitationLine: View {
    let event: CalendarEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: "\(AppModel.eventTitle(event.title)), \(CalendarWords.time(event.start.date))")
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(2)
            FreeLine(event: event)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, FloatingChrome.margin)
        .padding(.bottom, 10)
        .accessibilityElement(children: .combine)
    }
}
