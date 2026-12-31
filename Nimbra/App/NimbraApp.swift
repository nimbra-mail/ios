import SwiftUI
import Synchronization
import UIKit

@main
struct NimbraApp: App {
    @State private var app: AppModel
    @Environment(\.scenePhase) private var scenePhase
    // MARK: Notifications
    /// Answers notifications; the center keeps its delegate weakly.
    @State private var responder: NotificationResponder
    // MARK: Push
    /// The APNs token and the silent pushes.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    init() {
        AttachmentFiles.clearAtLaunch()
        let app = NimbraApp.makeModel()
        _app = State(initialValue: app)
        let responder = NotificationResponder(app: app)
        responder.start()
        _responder = State(initialValue: responder)
        delegate.app = app
    }

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            // `-DuoFrame landscape`: the app at an iPhone Duo's size, for screenshots.
            if let frame = DuoHarness.Frame.atLaunch {
                DuoHarness(frame: frame).environment(app)
            } else {
                RootView().environment(app)
            }
            #else
            RootView()
                .environment(app)
            #endif
        }
        .onChange(of: scenePhase) { _, phase in
            // Already on the way out: once the iPhone is locked, nothing protected can be written.
            if phase == .inactive { keepWriting() }
            if phase == .background { flush() }
            // MARK: Usage counts
            // Each time Nimbra comes to the front: one anonymous count (`UsageCounts`).
            if phase == .active { countOpen() }
        }
        // The hardware keyboard's shortcuts, in the iPad's menu bar.
        .commands { MailCommands(app: app) }
        // MARK: Notifications
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) { [app] in
            await app.runBackgroundRefresh()
        }
    }

    /// One anonymous count of this open, off the main actor (`UsageCounts`).
    private func countOpen() {
        let version = String(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)
        Task.detached(priority: .utility) { await UsageCounts.live().opened(osVersion: version) }
    }

    /// Debug builds open a sheet straight away, for screenshots: `-Present add-account`
    /// (09 · Add account), `-Present other-address` (10 · IMAP setup) or `-Present gmail`
    /// (the Gmail form, with an app password).
    private static var presentedAtLaunch: AddAccountStart? {
        #if DEBUG
        switch UserDefaults.standard.string(forKey: "Present") {
        case "add-account": .providers
        case "other-address": .otherAddress
        case "gmail": .gmail
        default: nil
        }
        #else
        nil
        #endif
    }

    /// The real engine, except in the unit tests' host (which make their own engines, and
    /// must not open the app's folders or Keychain) and, in debug builds, the demo launch
    /// with the sample mail (`-SignedIn YES`, for screenshots).
    private static func makeModel() -> AppModel {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return .sample(signedIn: false)
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "SignedIn") {
            // MARK: Signed out: `-SignedOut all` (nothing kept), `first` (one of them just signed
            // in to) or `one` (the others' mail is there).
            let demo = UserDefaults.standard.string(forKey: "SignedOut")
            let signedOut: Set<Account.ID> = if demo == "all" {
                Set(SampleData.spaced.map(\.id))
            } else if demo == "one" || demo == "first" || UserDefaults.standard.string(forKey: "SettingsScreen") == "signed-out" {
                [SampleData.personal.id]
            } else { [] }
            let app = AppModel.sample(
                offline: UserDefaults.standard.bool(forKey: "Offline"), signedOut: signedOut,
                appleContacts: UserDefaults.standard.string(forKey: "AppleContacts").flatMap(SampleContactSource.Demo.init) ?? .off,
                // MARK: First sync: `-FirstSync YES`, nothing kept and the first listing held.
                firstSync: UserDefaults.standard.bool(forKey: "FirstSync") || demo == "all",
                // MARK: Spaces: `-SampleSpaces YES`, Work, Personal and Side project.
                spaces: UserDefaults.standard.bool(forKey: "SampleSpaces"),
                // MARK: Gatekeeper: `-Gatekeeper YES`, four people waiting.
                gatekeeper: UserDefaults.standard.bool(forKey: "Gatekeeper"),
                // MARK: Templates: `-Templates none`, as before the first one is saved.
                templates: UserDefaults.standard.string(forKey: "Templates") == "none" ? [] : SampleData.templates
            )
            app.addingAccount = presentedAtLaunch
            // MARK: Compose
            app.startComposeDemo()
            // MARK: Settings: `-Present settings` (and `-SettingsScreen …`, see `SettingsRoute`).
            app.showsSettings = UserDefaults.standard.string(forKey: "Present") == "settings"
            // MARK: Search
            // `-Present search -SearchQuery mi`: People and the conversations for what is typed.
            app.isSearching = UserDefaults.standard.string(forKey: "Present") == "search"
            app.signedOut = signedOut
            if demo == "first" { app.reconnecting = SampleData.accounts.map(\.id) }
            app.startParityDemo()
            return app
        }
        #endif
        let app = AppModel()
        app.addingAccount = presentedAtLaunch
        return app
    }

    /// Writes what waits to be written while iOS still gives the app time. The engine
    /// stops writing after a few seconds, well within what a background task is given.
    private func flush() {
        let task = BackgroundTaskToken(name: "Saving mail")
        Task {
            await app.enteredBackground()
            await app.flush()
            // Changes to the calendar still in their undo time go now: iOS may not come back.
            await app.sendCalendarChanges()
            // Last, as it waits for the server; what it saved is then written too.
            await app.saveOpenMessage()
            await app.flush()
            // What the calendars say of it can wait until all is sent and written.
            await app.readChangedCalendars()
            task.end()
        }
    }

    /// Keeps the message being written on this iPhone.
    private func keepWriting() {
        let task = BackgroundTaskToken(name: "Keeping your message")
        Task {
            await app.keepOpenMessages()
            task.end()
        }
    }
}

/// Ends a UIKit background task exactly once, whether finished or expired by iOS.
private nonisolated final class BackgroundTaskToken: Sendable {
    private let id = Mutex(UIBackgroundTaskIdentifier.invalid)

    @MainActor
    init(name: String) {
        let task = UIApplication.shared.beginBackgroundTask(withName: name) { [self] in
            end()
        }
        id.withLock { $0 = task }
    }

    func end() {
        let task = id.withLock { current -> UIBackgroundTaskIdentifier in
            defer { current = .invalid }
            return current
        }
        guard task != .invalid else { return }
        MainActor.assumeIsolated {
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}
