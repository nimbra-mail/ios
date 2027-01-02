import SwiftUI
import WidgetKit

/// Nimbra's Home Screen widgets, the Mac's three: Unread, Accounts and Inbox. iOS starts this
/// program when one has to be drawn; it draws what the app wrote last (`WidgetSnapshot`).
@main
struct NimbraWidgets: WidgetBundle {
    var body: some Widget {
        UnreadWidget()
        AccountsWidget()
        InboxWidget()
    }
}

struct UnreadWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "unread", intent: SpaceOptions.self, provider: SnapshotProvider(followsSun: true)) { entry in
            WidgetFrame(entry: entry, sky: true) { UnreadView(snapshot: $0, space: entry.space?.name, now: entry.date) }
        }
        .configurationDisplayName("Unread")
        .description("How much unread mail you have.")
        .supportedFamilies([.systemSmall])
    }
}

struct AccountsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "accounts", intent: AccountsOptions.self, provider: SnapshotProvider()) { entry in
            WidgetFrame(entry: entry) { AccountsView(accounts: entry.places.isEmpty ? $0.accounts : entry.places, isSpaces: !entry.places.isEmpty, space: entry.space?.name) }
        }
        .configurationDisplayName("Accounts")
        .description("The unread mail in each of your accounts.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct InboxWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "inbox", intent: InboxOptions.self, provider: SnapshotProvider()) { entry in
            WidgetFrame(entry: entry, sky: entry.snapshot?.conversations.isEmpty == true) {
                InboxView(snapshot: $0, space: entry.space?.name, held: entry.undo, places: entry.places, isTogether: entry.isTogether)
            }
        }
        .configurationDisplayName("Inbox")
        .description("Your newest mail.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
