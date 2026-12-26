import SwiftUI

/// Welcome until an account is connected, then the tabs. Keeps the mail current while
/// the app is in front, and presents adding an account and alerts.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    /// The window's (a sheet's own content is always compact on the iPad).
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        @Bindable var app = app
        Group {
            switch app.phase {
            case .launching: Color.bgList.ignoresSafeArea()
            case .welcome: WelcomeView().accessibilityHidden(app.setsUpOverRoot)
            // Accounts just came from a computer: the tabs wait until its screen closes,
            // or VoiceOver would read them behind it.
            case .signedIn where app.setsUpOverRoot: Color.bgList.ignoresSafeArea()
            // The tabs, or the iPad's and the Duo's columns, by the window's width.
            case .signedIn: AdaptiveRoot()
            }
        }
        .animation(.smooth, value: app.phase)
        .task { await app.start() }
        // Whether the device has a network: the Inbox says Offline only when it is gone.
        .task { await app.followNetwork() }
        // Starts over when the app comes back to the front or another account is shown;
        // cancelled when it leaves.
        .task(id: Foreground(isActive: scenePhase == .active, phase: app.phase, account: app.accountID)) {
            guard scenePhase == .active else { return }
            await app.stayCurrent()
        }
        .sheet(item: $app.addingAccount) { start in
            AddAccountSheet(start: start)
        }
        // MARK: Setting up from a computer
        // Here rather than in Welcome, which gives way to the tabs once accounts came.
        .fullScreenCover(isPresented: $app.setsUpOverRoot) { PhoneSetupView() }
        // MARK: Compose
        .sheet(item: $app.presentedComposer) { composer in
            ComposeView(composer: composer)
                // The iPad's 720 pt page (04 · Compose); on the iPhone, the usual sheet.
                .presentationSizing(.compose)
        }
        .onOpenURL { url in
            if AppModel.isMessageLink(url) { app.openMessageLink(url) } else { app.openMailto(url) }
        }
        // MARK: Sending
        // What waits to be sent goes while the app is in front (`AppModel+Sending`).
        .task(id: Foreground(isActive: scenePhase == .active, phase: app.phase, account: nil)) {
            guard scenePhase == .active else { return }
            await app.keepOutboxMoving()
        }
        // MARK: Compose
        // Address suggestions learnt from mail, a page at a time while the app is in front.
        .task(id: Foreground(isActive: scenePhase == .active, phase: app.phase, account: nil)) {
            guard scenePhase == .active else { return }
            await app.learnContacts()
        }
        // MARK: Account pictures
        // As kept at once, then the provider asked once a run, when the accounts change.
        .task(id: app.phase == .signedIn ? app.accounts.map(\.id) : []) {
            guard app.phase == .signedIn else { return }
            await app.loadAccountPhotos()
        }
        // MARK: Notifications
        // Starts over when the snoozes change, to wait for the soonest.
        .task(id: OnTime(isActive: scenePhase == .active, phase: app.phase, snoozed: app.snoozedThreads)) {
            guard scenePhase == .active else { return }
            await app.stayOnTime()
        }
        .sheet(isPresented: $app.isAskingForNotifications, onDismiss: app.notNowNotifications) {
            NotificationAskSheet(isCentred: sizeClass == .regular)
        }
        .notificationsDemo()
        // MARK: Senders' pictures
        // What could not be asked for is asked again once the app is back in front or online.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { app.pictures.retry() }
        }
        .onChange(of: app.isOffline) { wasOffline, isOffline in
            if wasOffline, !isOffline { app.pictures.retry() }
        }
        // MARK: Reading
        // A thread that could not be loaded is read again once the connection is back.
        .onChange(of: app.isOffline) { wasOffline, isOffline in
            if wasOffline, !isOffline { Task { await app.retryUnreadable() } }
        }
        .onChange(of: app.hasNetwork) { hadNetwork, hasNetwork in
            if !hadNetwork, hasNetwork { Task { await app.retryUnreadable() } }
        }
        // MARK: Apple contacts
        .keepsSystemContactsCurrent()
        // MARK: Settings
        .sheet(isPresented: $app.showsSettings, onDismiss: app.settingsClosed) {
            SettingsSheet()
        }
        .appliesAppearance()
        .tintsWindows()
        .alert(app.alert?.title ?? "", isPresented: $app.showsRootAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
        // MARK: Sending
        .onChange(of: scenePhase, initial: true) { _, phase in app.isInFront = phase == .active }
        // Back online: messages closed offline are saved to Drafts.
        .onChange(of: app.isOffline) { wasOffline, isOffline in
            if wasOffline, !isOffline { Task { await app.saveHeldDrafts() } }
        }
        .tellsHeldSends()
    }

    private struct OnTime: Equatable {
        let isActive: Bool
        let phase: AppModel.Phase
        let snoozed: [Account.ID: [MailThread]]
    }

    private struct Foreground: Equatable {
        let isActive: Bool
        let phase: AppModel.Phase
        let account: Account.ID?
    }
}
