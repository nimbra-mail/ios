import SwiftUI

/// What to know of the calendar over the day: offline, or an account to sign in to again.
struct CalendarNotice: View {
    let icon: NimbraIcon
    let text: Text

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Icon(icon, size: 16)
            text
                .nimbraText(.footnote)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color.accentAmber)
        .padding(.horizontal, FloatingChrome.margin)
        .padding(.bottom, 10)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}
