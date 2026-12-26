import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Set up from my computer: the code, what the computer sends, and the accounts to sign in
/// to after, on the fake engine.
@MainActor
struct PhoneSetupTests {
    private static let code = "nimbra-setup:1:\(String(repeating: "A", count: 43)):9:192.0.2.1"
    private static let settings = Data(#"{"nimbra":"settings"}"#.utf8)

    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    private func flow(camera: Bool = true) -> PhoneSetupFlow {
        PhoneSetupFlow(camera: CameraAccess { camera }, deviceName: "Ana’s iPhone")
    }

    /// An engine a computer sends settings to, which add `added`.
    private func engine(accounts: [NimbraCore.Account] = [], added: [String]) -> FakeEngine {
        let engine = FakeEngine(accounts: accounts)
        engine.state.withLock {
            $0.phoneSetup = .success(Self.settings)
            $0.backupReview = BackupReview(accounts: accounts.map(\.email), added: added, missing: [])
        }
        // As the engine answers for an account without a sign-in.
        if accounts.isEmpty, let first = added.first {
            engine.fail("refreshMailbox", with: .SignedOut(accountId: "added-\(first)"), times: 100)
        }
        return engine
    }

    // MARK: The camera

    @Test func aRefusedCameraSaysSoAndIsAskedAgainOnComingBack() async {
        let refused = flow(camera: false)
        await refused.openCamera()
        #expect(refused.step == .failed(.camera))
        #expect(!refused.seesCamera)

        let allowed = flow()
        await allowed.openCamera()
        #expect(allowed.step == .scanning)
        #expect(allowed.seesCamera)
    }

    @Test func anyOtherCodeIsPassedOver() async {
        let engine = engine(added: ["ben@example.com"])
        let app = await app(engine)
        let flow = flow()
        for other in ["https://nimbra.me", "nimbra://message/1", "WIFI:S:home;;", ""] {
            await flow.scanned(other, with: app)
        }
        #expect(flow.step == .scanning)
        #expect(engine.state.withLock { $0.scans }.isEmpty)
    }

    // MARK: No account yet

    @Test func withNoAccountTheSettingsAreImportedAndTheAccountsAreToSignInTo() async {
        let engine = engine(added: ["ben@example.com", "cy@example.com"])
        let app = await app(engine)
        #expect(app.phase == .welcome)
        let flow = flow()
        await flow.scanned(Self.code, with: app)

        #expect(engine.state.withLock { $0.scans } == ["\(Self.code) Ana’s iPhone"])
        #expect(engine.state.withLock { $0.backupRead } == Self.settings)
        #expect(flow.pending == nil)
        let ids = ["added-ben@example.com", "added-cy@example.com"]
        #expect(flow.step == .imported(ids))
        #expect(app.signedOut == Set(ids))
        // Already in the app, for when it is closed halfway.
        #expect(app.phase == .signedIn)
    }

    @Test func anAccountSignedInToIsNoLongerWaiting() async {
        let engine = engine(added: ["ben@example.com", "cy@example.com"])
        let app = await app(engine)
        await flow().scanned(Self.code, with: app)
        engine.fail("refreshMailbox", with: .Offline, times: 100)
        #expect(await app.updateImapPassword("added-ben@example.com", password: "secret") == nil)
        #expect(!app.signedOut.contains("added-ben@example.com"))
    }

    @Test func settingsWithoutAnAccountStayOnWelcome() async {
        let app = await app(engine(added: []))
        let flow = flow()
        await flow.scanned(Self.code, with: app)
        #expect(flow.step == .imported([]))
        #expect(app.phase == .welcome)
    }

    // MARK: Accounts here already

    @Test func withAccountsTheImportIsReviewedFirst() async throws {
        let engine = engine(accounts: [Fixture.gmail], added: ["ben@example.com"])
        let app = await app(engine)
        let flow = flow()
        await flow.scanned(Self.code, with: app)
        let pending = try #require(flow.pending)
        #expect(pending.name == nil)
        #expect(!engine.calls.contains("importSettingsBackup"))
        #expect(app.accounts.count == 1)

        await flow.bring(pending, with: app)
        #expect(flow.step == .imported(["added-ben@example.com"]))
        #expect(app.signedOut == ["added-ben@example.com"])
    }

    // MARK: What goes wrong

    @Test(arguments: [
        (PhoneSetupError.NotFound, PhoneSetupFlow.Failure.notFound), (.Interrupted, .interrupted), (.Newer, .newer), (.NotACode, .interrupted),
    ])
    func eachFailureHasItsScreen(_ error: PhoneSetupError, _ failure: PhoneSetupFlow.Failure) async {
        let engine = FakeEngine()
        engine.state.withLock { $0.phoneSetup = .failure(error) }
        let app = await app(engine)
        let flow = flow()
        await flow.scanned(Self.code, with: app)
        #expect(flow.step == .failed(failure))
        #expect(app.alert == nil)
        #expect(!engine.calls.contains("importSettingsBackup"))
        flow.scanAgain()
        #expect(flow.step == .scanning)
    }

    @Test func leavingCancelsAndBringsNothing() async throws {
        let engine = FakeEngine()
        engine.state.withLock { $0.backupReview = BackupReview(accounts: [], added: ["ben@example.com"], missing: []) }
        let app = await app(engine)
        let flow = flow()
        let scan = Task { await flow.scanned(Self.code, with: app) }
        while engine.state.withLock({ $0.scans.isEmpty }) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(flow.step == .connecting)
        // Another code meanwhile starts nothing.
        await flow.scanned(Self.code, with: app)
        #expect(engine.state.withLock { $0.scans.count } == 1)

        flow.cancel()
        await scan.value
        #expect(!engine.calls.contains("reviewSettingsBackup"))
        #expect(app.allAccounts.isEmpty)
    }

    @Test func aRefusedImportSaysWhyAndLeavesTheCamera() async {
        let engine = engine(added: ["ben@example.com"])
        engine.fail("importSettingsBackup", with: .Failed(message: "Disk full"))
        let app = await app(engine)
        let flow = flow()
        await flow.scanned(Self.code, with: app)
        #expect(flow.step == .failed(.interrupted))
        #expect(app.alert != nil)
    }

    @Test func aFileIsAWayOut() async throws {
        let engine = engine(added: ["ben@example.com"])
        engine.state.withLock { $0.phoneSetup = .failure(.NotFound) }
        let app = await app(engine)
        let flow = flow()
        await flow.scanned(Self.code, with: app)
        let url = FileManager.default.temporaryDirectory.appending(path: "setup-\(UUID().uuidString).json")
        try Self.settings.write(to: url)
        await flow.importFile(url, with: app)
        #expect(flow.step == .imported(["added-ben@example.com"]))
        #expect(flow.done?.name == url.lastPathComponent)
    }

    // MARK: Around it

    @Test func onlyTheScreenOnTopShowsAnAlert() async {
        let app = await app(FakeEngine())
        app.alert = .invalid("No.")
        #expect(app.showsRootAlert)
        app.setsUpFromComputer = true
        #expect(!app.showsRootAlert && !app.showsSettingsAlert && app.showsAlert)
        #expect(app.setsUpOverRoot && !app.setsUpOverSettings)
        app.showsSettings = true
        #expect(!app.setsUpOverRoot && app.setsUpOverSettings)
    }

    @Test func theSentenceAfterImportingNamesTheComputer() {
        #expect(AppModel.importedSentence(nil, BackupReview(accounts: ["a@x.com"], added: [], missing: [])) == "Imported from your computer.")
        #expect(
            AppModel.importedSentence(nil, BackupReview(accounts: [], added: ["b@x.com"], missing: ["d@x.com"]))
                == "Imported from your computer. d@x.com is not on this iPhone: add it, then import again to bring back its signatures. Sign in to b@x.com in Settings › Accounts."
        )
    }
}
