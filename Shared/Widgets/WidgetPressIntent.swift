import AppIntents

/// Done, or its Undo, tapped on a conversation in the Inbox widget. Its intents are in both the
/// app and the widgets, and run in the app, which iOS starts in the background for it: only the
/// app has the mail.
struct WidgetPress {
    let id: WidgetSnapshot.Conversation.ID
    var undoes = false

    /// What the app does with it, set as it starts.
    @MainActor static var pressed: (@MainActor @Sendable (WidgetSnapshot.Conversation.ID, _ undoes: Bool) async -> Void)?

    @MainActor fileprivate func perform() async { await Self.pressed?(id, undoes) }
}

// Only Xcode 27 knows how to ask for the app (Swift 6.4).
#if compiler(>=6.4)
/// iOS draws the widget again as soon as this returns. Not offered in Shortcuts or Spotlight.
@available(iOS 27.0, *)
struct WidgetPressIntent: AppIntent {
    static let title: LocalizedStringResource = "Done"
    static let isDiscoverable = false
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Undo") var undoes: Bool
    @Parameter(title: "Account") var account: String
    @Parameter(title: "Inbox") var thread: String

    init() {}

    init(_ press: WidgetPress) {
        undoes = press.undoes
        account = press.id.account
        thread = press.id.thread
    }

    @MainActor func perform() async throws -> some IntentResult {
        await WidgetPress(id: .init(account: account, thread: thread), undoes: undoes).perform()
        return .result()
    }
}
#endif

/// The same before iOS 27, where `LiveActivityIntent` is what asks for the app, Live Activity
/// or not. Not used since: iOS 27 waits three seconds after one before it draws the widget again.
struct WidgetPressSessionIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Done"
    static let isDiscoverable = false

    // Built with Xcode 27, it is in the app alone too.
    #if compiler(>=6.4)
    @available(iOS 27.0, *)
    static var allowedExecutionTargets: IntentExecutionTargets { .main }
    #endif

    @Parameter(title: "Undo") var undoes: Bool
    @Parameter(title: "Account") var account: String
    @Parameter(title: "Inbox") var thread: String

    init() {}

    init(_ press: WidgetPress) {
        undoes = press.undoes
        account = press.id.account
        thread = press.id.thread
    }

    @MainActor func perform() async throws -> some IntentResult {
        await WidgetPress(id: .init(account: account, thread: thread), undoes: undoes).perform()
        return .result()
    }
}
