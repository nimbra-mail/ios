import Accessibility
import SwiftUI
import UniformTypeIdentifiers

/// Set up from my computer, over the whole screen: the camera on the code the computer
/// shows, what went wrong with its way out, then the accounts to sign in to. From Welcome,
/// and from Settings › Backup, where what comes is reviewed first (`BackupReviewSheet`).
struct PhoneSetupView: View {
    /// What Settings › Backup says once it closes.
    var finished: (String) -> Void = { _ in }
    @Environment(AppModel.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var flow = PhoneSetupView.flowAtLaunch
    @State private var picksFile = false
    /// Replace was tapped: the review's sheet closes on the import, not on leaving.
    @State private var replaces = false

    var body: some View {
        @Bindable var app = app
        Group {
            switch flow.step {
            case .scanning, .connecting: ScanCodeView(flow: flow, close: close)
            case .failed(let failure):
                PhoneSetupFailureView(failure: failure, close: close, scanAgain: flow.scanAgain) { picksFile = true }
            case .imported(let accounts): ReconnectView(accountIDs: accounts, close: close, open: open)
            }
        }
        .transition(.opacity)
        .animation(reduceMotion ? nil : .smooth, value: flow.step)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.bgList.ignoresSafeArea() }
        // The first time, and back from iOS Settings.
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await flow.openCamera()
        }
        .onChange(of: flow.step) { _, step in announce(step) }
        .onDisappear(perform: flow.cancel)
        .fileImporter(isPresented: $picksFile, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url): Task { await flow.importFile(url, with: app) }
            case .failure(let error as CocoaError) where error.code == .userCancelled: break
            case .failure(let error):
                app.alert = .invalid(String(localized: "It could not be opened: \(error.localizedDescription)"))
            }
        }
        .sheet(item: $flow.pending, onDismiss: reviewClosed) { pending in
            BackupReviewSheet(pending: pending) {
                replaces = true
                Task {
                    await flow.bring(pending, with: app)
                    replaces = false
                    // Nothing to sign in to: back to Settings, which says how it went.
                    if flow.step == .imported([]) { close() }
                }
            }
        }
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }

    /// Closed without Replace. A computer's code works once, so there is nothing to go back
    /// to; a file's failure still offers its ways out.
    private func reviewClosed() {
        if !replaces, flow.step == .connecting { close() }
    }

    private func close() {
        if let (name, review) = flow.done {
            // Only what is still to sign in to.
            var left = review
            let signedOut = Set(app.allAccounts.filter { app.signedOut.contains($0.id) }.map { $0.email.lowercased() })
            left.added.removeAll { !signedOut.contains($0.lowercased()) }
            finished(AppModel.importedSentence(name, left))
        }
        app.setsUpFromComputer = false
    }

    /// To the mail: Settings closes too.
    private func open() {
        close()
        app.showsSettings = false
    }

    /// Each step is another screen to VoiceOver, except reaching the computer, on the same one.
    private func announce(_ step: PhoneSetupFlow.Step) {
        if step == .connecting {
            AccessibilityNotification.Announcement(String(localized: "Connecting to your computer…")).post()
        } else {
            AccessibilityNotification.ScreenChanged().post()
        }
    }

    private static var flowAtLaunch: PhoneSetupFlow {
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "PhoneSetup") { return .demo(screen) }
        #endif
        return PhoneSetupFlow()
    }
}
