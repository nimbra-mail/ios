import SwiftUI
import WidgetKit

/// What every widget has: its background, and what it says until the app has some mail to show.
struct WidgetFrame<Inside: View>: View {
    let entry: SnapshotEntry
    /// On the Inbox Zero sky, light and dark alike.
    var sky = false
    @ViewBuilder let inside: (WidgetSnapshot) -> Inside

    var body: some View {
        Group {
            if let snapshot = entry.snapshot {
                // It names people, accounts and Spaces: marked private, for iOS to hide on a locked iPhone.
                inside(snapshot).privacySensitive()
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Image("Mark")
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Ink.accent)
                        .widgetAccentable()
                        .frame(height: 18)
                        .accessibilityHidden(true)
                    Spacer()
                    Text("Open Nimbra to see your mail.")
                        .font(.nimbra(13))
                        .foregroundStyle(Ink.second)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            }
        }
        // A widget's height is iOS's: past this, its lines would not hold in it.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .widgetURL((entry.space.map { .space($0.id) } ?? WidgetLink.inbox).url)
        .containerBackground(for: .widget) {
            if sky, entry.snapshot != nil { WidgetSky() } else { Ink.surface }
        }
    }
}

/// Opens a link in Nimbra where iOS lets part of a widget be tapped: a small one is tapped
/// whole (`widgetURL`).
struct Opens<Label: View>: View {
    let link: WidgetLink
    @ViewBuilder let label: Label
    @Environment(\.widgetFamily) private var family

    init(_ link: WidgetLink, @ViewBuilder label: () -> Label) {
        self.link = link
        self.label = label()
    }

    var body: some View {
        if family == .systemSmall {
            label
        } else {
            Link(destination: link.url) { label.contentShape(.rect) }
        }
    }
}

/// What a widget lists, or the Space it is set to.
struct WidgetHeading: View {
    let title: LocalizedStringKey
    let space: String?

    var body: some View {
        (space.map { Text(verbatim: $0) } ?? Text(title))
            .font(.nimbra(14, bold: true))
            .foregroundStyle(Ink.accent)
            .widgetAccentable()
            .lineLimit(1)
    }
}
