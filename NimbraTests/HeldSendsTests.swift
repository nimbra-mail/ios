import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Send later messages that cannot be protected when due, and closed messages that could not
/// be saved. Neither is ever sent or saved with less than it asks, lost, or shown to anyone
/// who only sees the lock screen.
@MainActor
struct HeldSendsTests {
    private static let ana = "ana@example.com"
    private static let due: Int64 = 1_799_999_000_000
    private let encrypted = MessageProtection(sign: false, encrypt: true, scheme: .openPgp)

    // MARK: Told

    @Test func aDueMessageThatCannotBeProtectedIsToldOnceAndNotSent() async {
        let (app, engine) = await started()
        await app.catchUpOutbox()
        #expect(app.heldSends.map(\.draft) == ["d1"])
        #expect(app.heldSendShown?.subject == "Salaries")
        #expect(app.heldSendShown?.problem == .missingKeys(scheme: .openPgp, addresses: [Self.ana]))
        #expect(queued(engine).isEmpty)
        // Not now: left alone until it is off the list, and still scheduled.
        if let held = app.heldSendShown { app.leaveHeldSend(held) }
        await app.catchUpOutbox()
        #expect(app.heldSends.isEmpty)
        #expect(engine.state.withLock { $0.scheduled.count } == 1)
        #expect(!engine.calls.contains { $0.hasPrefix("cancelScheduled") })
    }

    @Test func oneThatCanBeProtectedOrIsNotDueIsNotHeld() async {
        let (app, _) = await started { $0.problem = { _ in nil } }
        await app.catchUpOutbox()
        #expect(app.heldSends.isEmpty)
        let (later, _) = await started { state in
            state.scheduled = [ScheduledSend(draftId: "d1", atMs: 1_800_000_900_000, subject: "Salaries")]
        }
        await later.catchUpOutbox()
        #expect(later.heldSends.isEmpty)
    }

    @Test func itIsCheckedAsTheAliasItIsSentFrom() async {
        // Only the alias has no key: asked as the account itself, it would seem fine.
        let (app, _) = await started { state in
            state.accounts[0].aliases = [NimbraCore.Alias(address: "ana@work.example", name: "Ana", fromGmail: false)]
            state.draft = Self.draft(from: NimbraCore.Person(name: "Ana", address: "ana@work.example"))
            state.problem = { $0.from?.address == "ana@work.example" ? .noKey(scheme: .openPgp) : nil }
        }
        await app.catchUpOutbox()
        #expect(app.heldSends.first?.problem == .noKey(scheme: .openPgp))
    }

    @Test func aFromNotKnownHereIsCheckedAsItIs() async {
        let (app, _) = await started { state in
            state.draft = Self.draft(from: NimbraCore.Person(name: "Ana", address: "gone@work.example"))
            state.problem = { $0.from?.address == "gone@work.example" ? .noKey(scheme: .openPgp) : nil }
        }
        await app.catchUpOutbox()
        #expect(app.heldSends.first?.problem == .noKey(scheme: .openPgp))
    }

    @Test func aDraftThatCannotBeReadIsSaidWithoutGuessingWhy() async {
        let (app, engine) = await started()
        engine.fail("draft", with: .Failed(message: "That draft could not be read."), times: 5)
        await app.catchUpOutbox()
        let held = app.heldSends.first
        #expect(held?.problem == nil)
        #expect(held?.why == "Nimbra can’t read its draft on this iPhone.")
        #expect(held?.why.localizedCaseInsensitiveContains("key") == false)
    }

    @Test func whatCannotBeToldNowIsNotGuessed() async {
        let (app, engine) = await started()
        engine.fail("draft", with: .Offline, times: 5)
        await app.catchUpOutbox()
        #expect(app.heldSends.isEmpty)
    }

    @Test func theNotificationShowsNothingOfTheMessage() async throws {
        let (app, _) = await started()
        let notifier = try #require(app.notifier as? FakeNotifier)
        notifier.status = .allowed
        await app.loadNotificationSettings()
        await app.catchUpOutbox(inBackground: true)
        await app.catchUpOutbox(inBackground: true)
        let shown = notifier.shown.filter { $0.id.hasPrefix("send:") }
        #expect(shown.count == 1)
        for word in ["Salaries", Self.ana, "The number"] {
            #expect(shown.first.map { "\($0.title) \($0.body)" }?.contains(word) == false, "\(word)")
        }
        // Told in the app too, once it is opened.
        #expect(app.heldSendShown?.draft == "d1")
    }

    // MARK: Opened

    @Test func openTakesItOffSendLaterAndSaysWhatIsMissing() async throws {
        let (app, engine) = await started()
        await app.catchUpOutbox()
        await app.openHeldSend(try #require(app.heldSendShown))
        #expect(engine.state.withLock { $0.scheduled.isEmpty })
        #expect(app.composer?.subject == "Salaries")
        #expect(app.composer?.protection == encrypted)
        #expect(app.composer?.block?.problem == .missingKeys(scheme: .openPgp, addresses: [Self.ana]))
        #expect(app.heldSends.isEmpty)
        #expect(queued(engine).isEmpty)
    }

    @Test func oneThatCannotBeTakenOffStaysToBeOpened() async throws {
        let (app, engine) = await started()
        await app.catchUpOutbox()
        engine.fail("cancelScheduled", with: .Offline, times: 5)
        await app.openHeldSend(try #require(app.heldSendShown))
        #expect(app.composer == nil)
        #expect(app.heldSends.count == 1)
        #expect(engine.state.withLock { $0.scheduled.count } == 1)
    }

    /// The due send first: it went while Open waited, so nothing is opened to be sent twice.
    @Test func oneSentWhileOpenWaitedIsNotOpened() async throws {
        let (app, engine) = await started()
        await app.catchUpOutbox()
        let held = try #require(app.heldSendShown)
        let release = await holdLock()
        let opening = Task { await app.openHeldSend(held) }
        #expect(await eventually { app.heldSends.isEmpty })
        #expect(!engine.calls.contains { $0.hasPrefix("cancelScheduled") })
        engine.state.withLock { $0.scheduled = [] }
        release()
        await opening.value
        #expect(app.composer == nil)
        #expect(!engine.calls.contains { $0.hasPrefix("cancelScheduled") })
    }

    /// Open first: the due send waits until the message is off the list.
    @Test func theDueSendWaitsWhileOneIsTakenOff() async {
        let (app, engine) = await started()
        let before = dueSends(engine)
        let release = await holdLock()
        let sending = Task { await app.catchUpOutbox() }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(dueSends(engine) == before)
        engine.state.withLock { $0.scheduled = [] }
        release()
        await sending.value
        #expect(dueSends(engine) == before + 1)
        #expect(app.heldSends.isEmpty)
    }

    @Test func theLockIsFirstComeFirstServed() async {
        let lock = SendLaterLock()
        let order = Order()
        let tasks = (0..<5).map { turn in
            Task {
                await lock.whileHeld {
                    order.inside += 1
                    #expect(order.inside == 1)
                    await Task.yield()
                    order.turns.append(turn)
                    order.inside -= 1
                }
            }
        }
        for task in tasks { await task.value }
        #expect(order.turns == [0, 1, 2, 3, 4])
    }

    // MARK: Closed offline

    @Test func closedOfflineItIsKeptSaidOnceAndNeverReopens() async {
        let (app, engine, clock, store) = await writingApp()
        engine.fail("saveDraft", with: .Offline, times: 50)
        let composer = writing(app)
        app.close(composer)
        #expect(await eventually { app.heldDrafts.count == 1 })
        #expect(app.toast?.text.hasPrefix("You’re offline. Your draft is kept") == true)
        #expect(app.unsavedComposers.isEmpty)
        #expect(store.load().drafts.map(\.subject) == ["Lunch"])
        // However often it is tried, it stays put away and nothing more is said.
        app.toast = nil
        for _ in 0..<3 {
            clock.advance(by: .seconds(120))
            await app.catchUpOutbox()
            #expect(app.composer == nil)
            #expect(app.toast == nil)
        }
        #expect(app.heldDrafts.count == 1)
        // Back online, it is saved as it asked, and nothing of it stays here.
        engine.state.withLock { $0.failures = [:] }
        await app.saveHeldDrafts()
        #expect(engine.state.withLock { $0.savedDrafts.map(\.protection) } == [encrypted])
        #expect(app.heldDrafts.isEmpty)
        #expect(store.load().drafts.isEmpty)
    }

    @Test func undoOpensItAgainAndSendingItLeavesNothingBehind() async throws {
        let (app, engine, _, store) = await writingApp()
        engine.fail("saveDraft", with: .Offline, times: 50)
        let composer = writing(app)
        app.close(composer)
        #expect(await eventually { app.heldDrafts.count == 1 && app.toast != nil })
        // Undo, as the toast's button runs it.
        await app.run(try #require(app.toast?.action))
        #expect(app.composer === composer)
        #expect(composer.text == "Friday?")
        engine.state.withLock { $0.failures = [:] }
        await app.send(composer)
        #expect(queued(engine).last?.protection == encrypted)
        #expect(app.heldDrafts.isEmpty)
        #expect(store.load().drafts.isEmpty)
    }

    @Test func aRestartFindsItAndSavesIt() async {
        let (app, engine, _, store) = await writingApp()
        engine.fail("saveDraft", with: .Offline, times: 50)
        app.close(writing(app))
        #expect(await eventually { app.heldDrafts.count == 1 })
        // Another run, on what is on disk.
        let (again, fresh, _, _) = await writingApp(store: store)
        #expect(again.composer == nil)
        await again.saveHeldDrafts()
        let saved = fresh.state.withLock { $0.savedDrafts }
        #expect(saved.map(\.subject) == ["Lunch"])
        #expect(saved.map(\.protection) == [encrypted])
        #expect(store.load().drafts.isEmpty)
    }

    @Test func anyOtherFailureBringsItBackOnceThenKeepsIt() async {
        let (app, engine, clock, store) = await writingApp()
        engine.fail("saveDraft", with: .Failed(message: "no"), times: 50)
        let composer = writing(app)
        app.close(composer)
        #expect(await eventually { clock.advance(by: .seconds(1)); return app.composer === composer })
        #expect(composer.notice?.hasPrefix("Draft not saved") == true)
        composer.changed()
        app.close(composer)
        #expect(await eventually { app.heldDrafts.count == 1 })
        clock.advance(by: .seconds(5))
        await app.catchUpOutbox()
        #expect(app.composer == nil)
        #expect(store.load().drafts.count == 1)
    }

    @Test func removingItsAccountRemovesIt() async {
        let (app, engine, _, store) = await writingApp()
        engine.fail("saveDraft", with: .Offline, times: 50)
        app.close(writing(app))
        #expect(await eventually { app.heldDrafts.count == 1 })
        app.forgetHeldDrafts(of: "g1")
        #expect(app.heldDrafts.isEmpty)
        #expect(store.load().drafts.isEmpty)
    }

    @Test func whatIsKeptIsReadableByThisAppOnly() async throws {
        let store = Self.store()
        let composer = Composer(kind: .new, from: "g1")
        composer.subject = "Lunch"
        #expect(store.keep(HeldDraft(composer, id: UUID())))
        let folder = try #require(store.folder)
        let file = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let mode = { (url: URL) in try FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))[.posixPermissions] as? Int }
        #expect(try mode(folder) == 0o700)
        #expect(try mode(file) == 0o600)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    // MARK: Fixtures

    private final class Order {
        var inside = 0
        var turns: [Int] = []
    }

    /// Takes the one lock, and gives back what lets it go.
    private func holdLock() async -> () -> Void {
        let (stream, done) = AsyncStream.makeStream(of: Void.self)
        let (held, isHeld) = AsyncStream.makeStream(of: Void.self)
        Task {
            await SendLaterLock.shared.whileHeld {
                isHeld.finish()
                for await _ in stream {}
            }
        }
        for await _ in held {}
        return { done.finish() }
    }

    private static func draft(from: NimbraCore.Person? = nil) -> DraftMessage {
        DraftMessage(
            id: "d1", threadId: "t1", to: ana, cc: "", bcc: "", subject: "Salaries", body: "The number is 9", quoted: nil,
            html: "<div>The number is 9</div>", attachments: [], reply: nil, from: from,
            protection: MessageProtection(sign: false, encrypt: true, scheme: .openPgp)
        )
    }

    /// One message due, asking to be encrypted, with no key for who it is to.
    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.securities["g1"] = SecurityFixture.openpgp()
            state.scheduled = [ScheduledSend(draftId: "d1", atMs: Self.due, subject: "Salaries")]
            state.draft = Self.draft()
            state.problem = { $0.protection == nil ? nil : .missingKeys(scheme: .openPgp, addresses: ["ana@example.com"]) }
            setUp(&state)
        }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        return (app, engine)
    }

    private static func store() -> HeldDraftStore {
        HeldDraftStore(folder: FileManager.default.temporaryDirectory.appending(path: "held-\(UUID().uuidString)", directoryHint: .isDirectory))
    }

    private func writingApp(store: HeldDraftStore = store()) async -> (AppModel, FakeEngine, TestClock, HeldDraftStore) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.undoSendSeconds = 0
            state.securities["g1"] = SecurityFixture.openpgp(encrypt: true)
        }
        let clock = TestClock()
        let app = Fixture.app(engine)
        app.clock = clock.clock
        app.heldDraftStore = store
        await app.start()
        return (app, engine, clock, store)
    }

    private func writing(_ app: AppModel) -> Composer {
        let composer = Composer(kind: .new, from: "g1")
        composer.to = [Self.ana]
        composer.subject = "Lunch"
        composer.written = "<div>Friday?</div>"
        composer.text = "Friday?"
        composer.changed()
        app.composer = composer
        return composer
    }

    private func queued(_ engine: FakeEngine) -> [OutgoingMessage] { engine.state.withLock { $0.queued.map(\.message) } }

    private func dueSends(_ engine: FakeEngine) -> Int { engine.calls.count { $0.hasPrefix("sendDue ") } }
}
