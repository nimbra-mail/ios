import AppIntents

/// How the mail of several accounts is laid out. Without Spaces, by Space is by account.
nonisolated enum WidgetOrder {
    case spaces, accounts, together
}

/// How a large Inbox widget lists it, chosen on each widget (Edit Widget in its menu).
nonisolated enum InboxOrder: String, AppEnum {
    case spaces, grouped, together

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Conversations"
    static let caseDisplayRepresentations: [InboxOrder: DisplayRepresentation] = [
        .spaces: "By Space",
        .grouped: "By account",
        .together: "All together",
    ]

    var order: WidgetOrder {
        switch self {
        case .spaces: .spaces
        case .grouped: .accounts
        case .together: .together
        }
    }
}

/// What the Accounts widget counts the unread mail of.
nonisolated enum AccountsOrder: String, AppEnum {
    case spaces, accounts

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Accounts"
    static let caseDisplayRepresentations: [AccountsOrder: DisplayRepresentation] = [
        .spaces: "By Space",
        .accounts: "By account",
    ]
}
