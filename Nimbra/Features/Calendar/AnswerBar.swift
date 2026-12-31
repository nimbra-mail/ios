import NimbraCore
import SwiftUI

/// The bar while the day is open from an invitation's email: its answers alone.
struct AnswerBar: View {
    let event: CalendarEvent

    var body: some View {
        EventAnswers(event: event, height: TabBarGeometry.height - 12, isOnGlass: true)
            .padding(6)
            .glassEffect(.regular, in: .capsule)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}
