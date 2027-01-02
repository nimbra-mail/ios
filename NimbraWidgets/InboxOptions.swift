import AppIntents
import WidgetKit

/// What is chosen on an Inbox widget.
struct InboxOptions: WidgetOptions {
    static let title: LocalizedStringResource = "Inbox"

    @Parameter(title: "Space") var space: WidgetSpace?
    @Parameter(title: "Conversations", default: .spaces) var conversations: InboxOrder

    var order: WidgetOrder { conversations.order }

    /// A medium one has no room to group anything.
    static var parameterSummary: some ParameterSummary {
        When(widgetFamily: .equalTo, .systemLarge) {
            Summary {
                \.$space
                \.$conversations
            }
        } otherwise: {
            Summary { \.$space }
        }
    }
}
