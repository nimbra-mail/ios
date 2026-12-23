import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Signing and encrypting what is written. What every test here holds to: a message goes out
/// with all the protection it asks for, or it does not go, whatever happens on the way (an
/// error, another From, a draft opened again, Undo, Send later, trying again), unless the
/// person said to send this one without. No network, Keychain or real key.
@MainActor
struct ProtectionTests {
    private static let ana = "ana@example.com"
    private let both = MessageProtection(sign: true, encrypt: true, scheme: .openPgp)
    private let encrypted = MessageProtection(sign: false, encrypt: true, scheme: .openPgp)
    private let signed = MessageProtection(sign: true, encrypt: false, scheme: .openPgp)
    private let missing = ProtectionProblem.missingKeys(scheme: .openPgp, addresses: [ana])
    private let noKey = ProtectionProblem.noKey(scheme: .openPgp)

    // MARK: What a message asks for

    @Test func aNewMessageStartsWithItsAccountsDefaults() async throws {
        let (app, _, _) = await started { $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true) }
        await app.compose()
        let composer = try #require(app.composer)
        #expect(await eventually { composer.protection == both })
    }

    @Test func anAccountWithNothingToSignWithAsksForNothing() async {
        let (app, engine, _) = await started()
        await app.send(writing(app))
        #expect(queued(engine).count == 1)
        #expect(queued(engine).last?.protection == nil)
        #expect(!engine.calls.contains { $0.hasPrefix("protectionProblem") })
    }

    @Test func theDefaultsAreReadBeforeSendEvenWhenTheComposerNeverDid() async {
        let (app, engine, _) = await started { $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true) }
        await app.send(writing(app))
        #expect(queued(engine).last?.protection == both)
    }

    @Test func offIsThePersonsChoiceAndStays() async {
        let (app, engine, _) = await started { $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true) }
        let composer = writing(app)
        #expect(await app.ensureProtection(composer) == nil)
        app.setProtection(sign: false, encrypt: false, for: composer)
        await app.send(composer)
        #expect(queued(engine).count == 1)
        #expect(queued(engine).last?.protection == nil)
    }

    @Test func nothingIsChosenBeforeTheDefaultsAreRead() async {
        let (app, _, _) = await started(encrypting: true)
        let composer = writing(app)
        app.setProtection(sign: false, encrypt: false, for: composer)
        _ = await app.ensureProtection(composer)
        #expect(composer.protection == encrypted)
    }

    // MARK: Errors

    @Test func aKeychainThatRefusesStopsSend() async {
        let (app, engine, _) = await started { $0.securities["g1"] = SecurityFixture.openpgp(encrypt: true) }
        engine.fail("accountSecurity", with: .Keychain(message: "locked"), times: 50)
        let composer = writing(app)
        await app.send(composer)
        #expect(queued(engine).isEmpty)
        #expect(app.composer === composer)
        #expect(composer.notice != nil)
        #expect(!composer.isSending)
        #expect(!(await app.scheduleSend(composer, at: Date(milliseconds: 1_800_000_500_000))))
        #expect(queued(engine).isEmpty)
        // Once it answers, the message goes with what the account asks.
        engine.state.withLock { $0.failures = [:] }
        await app.send(composer)
        #expect(queued(engine).last?.protection == encrypted)
    }

    @Test func aCheckThatFailsStopsSend() async {
        let (app, engine, _) = await started(encrypting: true)
        engine.fail("protectionProblem", with: .Failed(message: "no"))
        let composer = writing(app)
        await app.send(composer)
        #expect(queued(engine).isEmpty)
        #expect(composer.protection == encrypted)
        await app.send(composer)
        #expect(queued(engine).last?.protection == encrypted)
    }

    @Test func aMissingKeyShowsTheCardAndSendsNothing() async throws {
        let (app, engine, _) = await started(encrypting: true) { $0.problem = Self.noKeyForAna }
        let composer = writing(app)
        await app.send(composer)
        #expect(queued(engine).isEmpty)
        let block = try #require(composer.block)
        #expect(block.problem == missing)
        #expect(block.isEncrypting)
        // Send again is not a yes: it is asked again.
        for _ in 0..<3 { await app.send(composer) }
        #expect(queued(engine).isEmpty)
        #expect(composer.protection == encrypted)
    }

    @Test func whatTheEngineRefusesAsItTakesTheMessageShowsTheCardToo() async {
        let (app, engine, _) = await started(encrypting: true)
        engine.fail("queueSend", with: .Protection(problem: missing))
        let composer = writing(app)
        await app.send(composer)
        #expect(composer.block?.problem == missing)
        #expect(composer.protection == encrypted)
        #expect(queued(engine).isEmpty)
    }

    @Test func aMessageClosedWhileSendAsksComesBackWithWhy() async {
        let (app, engine, clock) = await started(encrypting: true) { $0.problem = Self.noKeyForAna }
        let composer = writing(app)
        composer.isSaving = true
        let sending = Task { await app.send(composer) }
        #expect(await eventually { composer.isSending })
        app.presentedComposer = nil
        #expect(app.composer == nil)
        composer.isSaving = false
        #expect(await eventually { clock.advance(by: .seconds(1)); return !composer.isSending })
        await sending.value
        #expect(app.composer === composer)
        #expect(composer.block?.problem == missing)
        #expect(queued(engine).isEmpty)
    }

    // MARK: Send unencrypted

    @Test func sendUnencryptedIsForThatSendingAlone() async throws {
        let (app, engine, clock) = await started(encrypting: true, undo: 10) { $0.problem = Self.noKeyForAna }
        let composer = writing(app)
        await app.send(composer)
        let sending = Task { await app.sendWithout(composer) }
        #expect(await eventually { app.outbox.count == 1 })
        #expect(queued(engine).count == 1)
        #expect(queued(engine).last?.protection == nil)
        // Taken back, it asks for everything again.
        #expect(await app.undoSend(app.outbox[0].id))
        #expect(composer.protection == encrypted)
        clock.advance(by: .seconds(20))
        await sending.value
        await app.send(composer)
        #expect(queued(engine).count == 1)
        #expect(composer.block?.problem == missing)
    }

    @Test func sendUnencryptedStillSigns() async {
        let (app, engine, _) = await started {
            $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true)
            $0.problem = Self.noKeyForAna
        }
        let composer = writing(app)
        await app.send(composer)
        await app.sendWithout(composer)
        #expect(queued(engine).last?.protection == signed)
    }

    @Test func unsignedIsAskedForOnItsOwn() async throws {
        // No key at all: neither encrypting nor signing can be done.
        let (app, engine, _) = await started {
            $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true)
            $0.problem = { $0.protection == nil ? nil : .noKey(scheme: .openPgp) }
        }
        let composer = writing(app)
        await app.send(composer)
        #expect(composer.block?.isEncrypting == true)
        await app.sendWithout(composer)
        // Unencrypted was allowed; unsigned was not yet.
        #expect(queued(engine).isEmpty)
        #expect(composer.block?.isEncrypting == false)
        await app.sendWithout(composer)
        #expect(queued(engine).count == 1)
        #expect(queued(engine).last?.protection == nil)
        #expect(composer.protection == both)
    }

    @Test(arguments: ["recipient", "words", "subject", "from"])
    func sendUnencryptedNoLongerCountsOnceTheMessageChanged(_ change: String) async throws {
        let (app, engine, _) = await started(encrypting: true) { $0.problem = Self.noKeyForAna }
        let composer = writing(app)
        await app.send(composer)
        let allowed = SendWithout(account: composer.from, message: composer.outgoing, encryption: true, signature: false)
        switch change {
        case "recipient": composer.add("eve@example.com", to: .cc)
        case "words":
            composer.written = "<div>Something private</div>"
            composer.text = "Something private"
        case "subject": composer.subject = "Private"
        default: await app.setFrom("i1", for: composer)
        }
        app.composerChanged(composer)
        await app.send(composer, without: allowed)
        #expect(queued(engine).isEmpty)
        #expect(composer.block != nil)
    }

    @Test func aRefusedMessageComesBackAskingForAllOfIt() async {
        let (app, engine, _) = await started(encrypting: true)
        engine.state.withLock { $0.outcomes = [.refused(message: "Too large.")] }
        let composer = writing(app)
        await app.send(composer)
        #expect(app.composer === composer)
        #expect(composer.protection == encrypted)
        await app.send(composer)
        #expect(queued(engine).map(\.protection) == [encrypted, encrypted])
    }

    // MARK: Undo and Send later

    @Test func undoKeepsTheProtection() async {
        let (app, engine, clock) = await started(encrypting: true, undo: 10)
        let composer = writing(app)
        let sending = Task { await app.send(composer) }
        #expect(await eventually { app.outbox.count == 1 })
        #expect(await app.undoSend(app.outbox[0].id))
        #expect(composer.protection == encrypted)
        clock.advance(by: .seconds(20))
        await sending.value
        // The engine's time moves on too, so this one is held for the undo time as well.
        engine.state.withLock { $0.now += 20_000 }
        let again = Task { await app.send(composer) }
        #expect(await eventually { app.outbox.count == 1 })
        #expect(queued(engine).map(\.protection) == [encrypted, encrypted])
        clock.advance(by: .seconds(20))
        await again.value
    }

    @Test func sendLaterAsksTooAndStaysForLater() async {
        let (app, engine, _) = await started(encrypting: true) { $0.problem = Self.noKeyForAna }
        let composer = writing(app)
        let at = Date(milliseconds: 1_800_000_500_000)
        #expect(!(await app.scheduleSend(composer, at: at)))
        #expect(queued(engine).isEmpty)
        #expect(composer.block?.sendAt == at)
        // Send unencrypted there is still for later, not now.
        await app.sendWithout(composer)
        #expect(engine.state.withLock { $0.sends.isEmpty })
        #expect(engine.state.withLock { $0.scheduled.map(\.atMs) } == [at.milliseconds])
        #expect(queued(engine).last?.protection == nil)
    }

    @Test func sendLaterKeepsTheProtection() async {
        let (app, engine, _) = await started(encrypting: true)
        #expect(await app.scheduleSend(writing(app), at: Date(milliseconds: 1_800_000_500_000)))
        #expect(queued(engine).last?.protection == encrypted)
    }

    // MARK: Another From

    @Test func anotherFromNeverTakesProtectionAway() async {
        let (app, engine, _) = await started { $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true) }
        let composer = writing(app)
        _ = await app.ensureProtection(composer)
        await app.setFrom("i1", for: composer)
        // The other account has nothing to sign or encrypt with: it still asks, so it stops.
        #expect(composer.protection == both)
        let noKey = noKey
        engine.state.withLock { $0.problem = { _ in noKey } }
        await app.send(composer)
        #expect(queued(engine).isEmpty)
        #expect(composer.block != nil)
    }

    @Test func thereAndBackAgainReadsTheDefaultsAgain() async {
        // Changed away before the first account's defaults were read, and back.
        let (app, engine, _) = await started(encrypting: true)
        let composer = writing(app)
        await app.setFrom("i1", for: composer)
        await app.setFrom("g1", for: composer)
        await app.send(composer)
        #expect(queued(engine).last?.protection == encrypted)
    }

    @Test func anotherFromBringsItsOwnDefaultsAndStandard() async {
        let (app, engine, _) = await started {
            $0.securities["g1"] = SecurityFixture.openpgp(sign: true)
            $0.securities["i1"] = SecurityFixture.smime(encrypt: true)
        }
        let composer = writing(app)
        _ = await app.ensureProtection(composer)
        await app.setFrom("i1", for: composer)
        await app.send(composer)
        #expect(engine.state.withLock { $0.queued.last?.account } == "i1")
        #expect(queued(engine).last?.protection == MessageProtection(sign: true, encrypt: true, scheme: .smime))
    }

    @Test func anotherFromWhoseDefaultsCannotBeReadStopsSend() async {
        let (app, engine, _) = await started { $0.securities["i1"] = SecurityFixture.smime(encrypt: true) }
        let composer = writing(app)
        _ = await app.ensureProtection(composer)
        engine.fail("accountSecurity", with: .Keychain(message: "locked"), times: 50)
        await app.setFrom("i1", for: composer)
        await app.send(composer)
        #expect(queued(engine).isEmpty)
    }

    @Test func theOldAccountsPublicKeyDoesNotGoWithAnotherFrom() async {
        let (app, _, _) = await started {
            $0.securities["g1"] = SecurityFixture.openpgp()
            $0.ownKeys["g1"] = SecurityFixture.key("own")
        }
        let composer = writing(app)
        _ = await app.ensureProtection(composer)
        app.setAttachesKey(true, for: composer)
        #expect(composer.attachesKey)
        #expect(composer.outgoing.files.count == 1)
        await app.setFrom("i1", for: composer)
        #expect(!composer.attachesKey)
        #expect(composer.outgoing.files.isEmpty)
        // Back on the account that has one, it goes again, as was asked.
        await app.setFrom("g1", for: composer)
        #expect(composer.attachesKey)
    }

    // MARK: Drafts

    @Test func aDraftIsSavedAsItAsks() async {
        let (app, engine, _) = await started(encrypting: true)
        let composer = writing(app)
        composer.changed()
        await app.saveDraft(composer)
        #expect(engine.state.withLock { $0.savedDrafts.map(\.protection) } == [encrypted])
    }

    @Test func aDraftIsNotSavedBeforeTheDefaultsAreKnown() async {
        let (app, engine, _) = await started(encrypting: true)
        engine.fail("accountSecurity", with: .Keychain(message: "locked"), times: 50)
        let composer = writing(app)
        composer.changed()
        await app.saveDraft(composer)
        #expect(engine.state.withLock { $0.savedDrafts.isEmpty })
        #expect(composer.isDirty)
    }

    @Test func aClosedMessageThatCannotBeProtectedComesBack() async {
        let (app, engine, clock) = await started(encrypting: true)
        let composer = writing(app)
        _ = await app.ensureProtection(composer)
        composer.changed()
        engine.fail("saveDraft", with: .Protection(problem: noKey), times: 50)
        app.close(composer)
        #expect(app.composer == nil)
        #expect(await eventually { app.unsavedComposers.count == 1 })
        #expect(await eventually { clock.advance(by: .seconds(1)); return app.composer === composer })
        #expect(engine.state.withLock { $0.savedDrafts.isEmpty })
        #expect(composer.text == "Friday?")
        #expect(composer.protection == encrypted)
        #expect(composer.notice?.hasPrefix("Draft not saved") == true)
    }

    @Test func oneThatCouldNotBeSavedWaitsWhileAnotherIsWritten() async {
        let (app, engine, clock) = await started()
        let first = writing(app)
        first.changed()
        engine.fail("saveDraft", with: .Failed(message: "no"), times: 50)
        let second = writing(app)
        app.close(first)
        #expect(await eventually { app.unsavedComposers.count == 1 })
        #expect(app.composer === second)
        #expect(app.alert != nil)
        app.discard(second)
        #expect(await eventually { clock.advance(by: .seconds(1)); return app.composer === first })
        #expect(app.unsavedComposers.isEmpty)
    }

    @Test func aReopenedDraftAsksForWhatItWasSavedWith() async {
        // Its account asks for nothing by itself.
        let (app, engine, _) = await started {
            $0.securities["g1"] = SecurityFixture.openpgp()
            $0.problem = Self.noKeyForAna
        }
        let composer = Composer(draft: draft(encrypted), from: "g1")
        app.present(composer)
        #expect(composer.protection == encrypted)
        await app.send(composer)
        #expect(queued(engine).isEmpty)
        #expect(composer.block != nil)
    }

    @Test func aReopenedDraftStaysOffWhenItWasSavedSo() async {
        let (app, _, _) = await started { $0.securities["g1"] = SecurityFixture.openpgp(sign: true, encrypt: true) }
        let composer = Composer(draft: draft(nil), from: "g1")
        app.present(composer)
        _ = await app.ensureProtection(composer)
        #expect(composer.protection == nil)
    }

    // MARK: Answers

    @Test func anAnswerToEncryptedMailIsEncrypted() async {
        let (app, _, _) = await started { state in
            state.securities["g1"] = SecurityFixture.openpgp()
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = [Fixture.row("t1")]
            state.start = DraftStart(
                subject: "Re: Hi", to: [Self.ana], cc: [], bcc: [], quoted: "The number is 9", kept: [], reply: nil, signature: nil, from: "ana@gmail.com"
            )
            let answered = SecurityFixture.message(security: SecurityFixture.security(nil, .decrypted))
            state.kept["t1"] = NimbraCore.MailThread(id: "t1", messages: [answered])
        }
        await app.startAnswer(.reply, to: Nimbra.MailThread.ID(account: "g1", thread: "t1"))
        #expect(app.composer?.protection == encrypted)
    }

    // MARK: Find key

    @Test func findKeyAsksTheirDomainAndNeverTheKeyServerByItself() async {
        let (app, engine, _) = await started(encrypting: true) {
            $0.problem = Self.noKeyForAna
            $0.keyless = [Self.ana]
        }
        let composer = writing(app)
        await app.send(composer)
        // Not even when asked for before their own domains were.
        await app.findKeys(composer, onServer: true)
        #expect(!engine.calls.contains { $0.hasPrefix("keyserver") })
        await app.findKeys(composer, onServer: false)
        #expect(composer.block?.step == .noneOnDomain)
        #expect(engine.calls.contains("discover \(Self.ana)"))
        #expect(!engine.calls.contains { $0.hasPrefix("keyserver") })
        // The button is the key server's now, and only its tap asks it.
        #expect(composer.block?.asksServer == true)
        await app.findKeys(composer, onServer: true)
        #expect(composer.block?.step == .noneOnServer)
        #expect(engine.calls.contains("keyserver \(Self.ana)"))
        #expect(queued(engine).isEmpty)
    }

    @Test func aFoundKeyIsSaidAndNothingIsSentByItself() async {
        let (app, engine, _) = await started(encrypting: true) {
            $0.problem = Self.noKeyForAna
            $0.keyless = [Self.ana]
            $0.onDomain = [Self.ana]
        }
        let composer = writing(app)
        await app.send(composer)
        await app.findKeys(composer, onServer: false)
        #expect(composer.block == nil)
        #expect(composer.foundKeys)
        #expect(queued(engine).isEmpty)
        engine.state.withLock { $0.problem = { _ in nil } }
        await app.send(composer)
        #expect(queued(engine).last?.protection == encrypted)
    }

    @Test func aSearchThatFailedSaysSoRatherThanThatThereIsNoKey() async {
        let (app, engine, _) = await started(encrypting: true) {
            $0.problem = Self.noKeyForAna
            $0.keyless = [Self.ana]
        }
        let composer = writing(app)
        await app.send(composer)
        engine.fail("discover", with: .Offline, times: 5)
        await app.findKeys(composer, onServer: false)
        guard case .failed(_, false) = composer.block?.step else {
            Issue.record("It should say the search failed")
            return
        }
        #expect(composer.block?.asksServer == false)
    }

    // MARK: Words

    @Test func everyProblemSaysWhichStandardItIsAbout() {
        let keys = MailError.protection(.missingKeys(scheme: .openPgp, addresses: [Self.ana])).message
        let certificates = MailError.protection(.missingKeys(scheme: .smime, addresses: [Self.ana])).message
        #expect(keys.contains("OpenPGP key"))
        #expect(certificates.contains("certificate"))
        #expect(keys.contains(Self.ana) && certificates.contains(Self.ana))
        #expect(MailError.protection(.noKey(scheme: .openPgp)).message != MailError.protection(.noKey(scheme: .smime)).message)
    }

    // MARK: Fixtures

    /// No key for Ana, as the engine says of anything that is to be encrypted.
    private nonisolated static let noKeyForAna: @Sendable (OutgoingMessage) -> ProtectionProblem? = { message in
        message.protection?.encrypt == true ? .missingKeys(scheme: .openPgp, addresses: ["ana@example.com"]) : nil
    }

    private func queued(_ engine: FakeEngine) -> [OutgoingMessage] {
        engine.state.withLock { $0.queued.map(\.message) }
    }

    private func draft(_ protection: MessageProtection?) -> DraftMessage {
        DraftMessage(
            id: "d1", threadId: "t1", to: Self.ana, cc: "", bcc: "", subject: "Hi", body: "x", quoted: nil, html: "<div>x</div>",
            attachments: [], reply: nil, from: nil, protection: protection
        )
    }

    private func started(
        encrypting: Bool = false, undo: UInt32 = 0, _ setUp: (inout FakeEngine.State) -> Void = { _ in }
    ) async -> (AppModel, FakeEngine, TestClock) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.undoSendSeconds = undo
            if encrypting { state.securities["g1"] = SecurityFixture.openpgp(encrypt: true) }
            setUp(&state)
        }
        let clock = TestClock()
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        return (app, engine, clock)
    }

    private func writing(_ app: AppModel) -> Composer {
        let composer = Composer(kind: .new, from: "g1")
        composer.to = [Self.ana]
        composer.subject = "Lunch"
        composer.written = "<div>Friday?</div>"
        composer.text = "Friday?"
        app.composer = composer
        return composer
    }
}
