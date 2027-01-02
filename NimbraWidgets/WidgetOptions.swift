import AppIntents
import WidgetKit

/// What is chosen on a widget.
nonisolated protocol WidgetOptions: WidgetConfigurationIntent {
    var space: WidgetSpace? { get }
    var order: WidgetOrder { get }
}

/// Those of the Unread widget.
struct SpaceOptions: WidgetOptions {
    static let title: LocalizedStringResource = "Space"

    @Parameter(title: "Space") var space: WidgetSpace?

    var order: WidgetOrder { .together }

    static var parameterSummary: some ParameterSummary { Summary { \.$space } }
}

struct AccountsOptions: WidgetOptions {
    static let title: LocalizedStringResource = "Accounts"

    @Parameter(title: "Space") var space: WidgetSpace?
    @Parameter(title: "Accounts", default: .spaces) var accounts: AccountsOrder

    var order: WidgetOrder { accounts == .spaces ? .spaces : .accounts }

    static var parameterSummary: some ParameterSummary {
        Summary {
            \.$space
            \.$accounts
        }
    }
}
