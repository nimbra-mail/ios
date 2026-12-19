import SwiftUI

/// The kit's Nav Title: a screen's title in Headline in the top bar, with an optional
/// Overline under it (the date, the account, "If nobody replies").
struct NavTitle: View {
    let title: Text
    var subtitle: Text?
    /// The Overline's color: tertiary, or amber for the Inbox's Offline state (14 · Offline).
    var subtitleColor = Color.textTertiary
    var wrapsAtAccessibilitySizes = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: 0) {
            title
                .nimbraText(.headline)
                .foregroundStyle(Color.textPrimary)
            if let subtitle {
                subtitle
                    .textCase(.uppercase)
                    .nimbraText(.overline)
                    .foregroundStyle(subtitleColor)
                    // A long weekday ("ВОСКРЕСЕНЬЕ, 13 ДЕК.") shrinks a little before it cuts off.
                    .minimumScaleFactor(0.8)
            }
        }
        .lineLimit(wrapsAtAccessibilitySizes && dynamicTypeSize.isAccessibilitySize ? nil : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}
