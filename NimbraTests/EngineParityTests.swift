import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What core 0.1.67 brings: unread messages a conversation opens on, a certificate for
/// another name in IMAP setup, Empty Trash and Spam, images in reader mode, the badge for
/// all folders, and a draft sent or deleted elsewhere while it is open. No network.
@MainActor
struct EngineParityTests {
    // MARK: Unread messages

    @Test func aMessageKeepsWhetherItWasUnread() {
        let person = NimbraCore.Person(name: "Mira", address: "mira@example.com")
        let mail = { (unread: Bool) in
            MailMessage(
                key: "", from: person, to: [], cc: [], bcc: [], replyTo: nil, sender: "Mira", address: person.address, others: [],
                messageId: "<m@x>", timestampMs: 0, snippet: "", blocks: [], text: "", html: nil, attachments: [], unsubscribe: nil,
                authenticity: .pass, ownCopy: false, unread: unread
            )
        }
        #expect(Message(mail(true)).unread)
        #expect(!Message(mail(false)).unread)
    }

    @Test func theSampleConversationOpensOnItsUnreadMessages() throws {
        let thread = try SampleEngine().readThread(accountId: SampleData.work.id, threadId: "launch")
        let messages = thread.messages.map(Message.init)
        // Jonah's came since it was read: it opens with the latest; the first stays a line.
        #expect(messages.map(\.unread) == [false, true, true])
        #expect(Folding.opening(messages) == [messages[1].id])
    }

    // MARK: A certificate for another name

    @Test func aCertificateForAnotherNameIsAnError() {
        let error = MailError(NimbraError.CertificateName(incoming: true, host: "mail.ana.org", names: ["*.hoster.net"], suggested: "box1.hoster.net"))
        #expect(error == .certificateName(incoming: true, host: "mail.ana.org", names: ["*.hoster.net"], suggested: "box1.hoster.net"))
        #expect(error.message.contains("box1.hoster.net"))
        #expect(error.message.hasPrefix("The incoming (IMAP)"))
        let none = MailError(NimbraError.CertificateName(incoming: false, host: "smtp.ana.org", names: ["a.net", "b.net"], suggested: nil))
        #expect(none.message == "smtp.ana.org’s certificate is for a.net and b.net, so Nimbra did not connect.")
    }

    @Test func imapSetupOffersTheCertificatesNameAndUsesItOnYes() async {
        let engine = FakeEngine()
        let servers = MailServers(
            username: "ana@ana.org",
            imap: MailServer(host: "mail.ana.org", port: 993, security: .tls),
            smtp: MailServer(host: "smtp.ana.org", port: 465, security: .tls)
        )
        engine.state.withLock { $0.discovery = .servers(servers: servers) }
        engine.fail("addImapAccount", with: .CertificateName(incoming: true, host: "mail.ana.org", names: ["*.hoster.net"], suggested: "box1.hoster.net"))
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@ana.org"
        setup.password = "secret"
        await setup.submit(with: app)

        let offer = ImapSetup.CertificateOffer(incoming: true, name: "box1.hoster.net")
        #expect(setup.notice == .certificate(offer))
        #expect(setup.confirming == offer)
        #expect(setup.step == .servers)
        #expect(!setup.isDone)

        await setup.useCertificateName(offer, with: app)
        #expect(setup.confirming == nil)
        #expect(setup.incoming.host == "box1.hoster.net")
        #expect(engine.calls.contains("addImap ana@ana.org box1.hoster.net:993 smtp.ana.org:465 ana@ana.org"))
        #expect(setup.isDone)
    }

    @Test func signingInAgainSaysWhichNamesTheCertificateIsFor() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        engine.fail("updateImapPassword", with: .CertificateName(incoming: false, host: "smtp.example.org", names: ["mx.hoster.net"], suggested: "mx.hoster.net"))
        let refusal = await app.updateImapPassword("i1", password: "new")
        #expect(refusal?.message == "smtp.example.org’s certificate is for mx.hoster.net, so Nimbra did not connect.")
    }

    // MARK: Empty Trash and Spam

    @Test func emptyTrashDeletesEverythingAndListsItAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let trash = ListingKey(account: "g1", mailbox: .trash)
        engine.state.withLock {
            $0.cached[trash] = [Fixture.row("t1"), Fixture.row("t2")]
            $0.binned["g1"] = [.trash: 7]
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.show(trash)
        #expect(app.listings[trash]?.threads.count == 2)

        engine.state.withLock { $0.fresh[trash] = ThreadPage(threads: [], nextPage: nil) }
        #expect(await app.emptyBin(trash) == .emptied(7))
        #expect(engine.calls.contains("emptyBin g1 trash"))
        #expect(app.listings[trash]?.threads.isEmpty == true)
        #expect(app.toast?.text == "Deleted 7 messages from Trash permanently.")

        // Nothing left: it says so.
        #expect(await app.emptyBin(trash) == .emptied(0))
        #expect(app.toast?.text == "Trash was already empty.")
    }

    @Test func emptySpamAsksForFullAccessFirst() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let spam = ListingKey(account: "g1", mailbox: .spam)
        engine.state.withLock { $0.cached[spam] = [Fixture.row("s1")] }
        let app = Fixture.app(engine)
        await app.start()
        await app.show(spam)
        engine.fail("emptyBin", with: .NeedsFullAccess)
        #expect(await app.emptyBin(spam) == .needsFullAccess("g1"))
        #expect(app.alert == nil)
        // Listed again: what is still there comes back.
        #expect(app.listings[spam]?.threads.map(\.id.thread) == ["s1"])
    }

    @Test func emptyingEveryAccountsTrashEmptiesEachAccount() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { $0.binned = ["g1": [.trash: 2], "i1": [.trash: 3]] }
        let app = Fixture.app(engine)
        await app.start()
        let every = ListingKey.every(.trash)
        #expect(app.binAccounts(every) == ["g1", "i1"])
        #expect(await app.emptyBin(every) == .emptied(5))
        #expect(engine.calls.contains("emptyBin g1 trash"))
        #expect(engine.calls.contains("emptyBin i1 trash"))
    }

    @Test func aFailureSaysTheBinWasNotEmptied() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        engine.fail("emptyBin", with: .Failed(message: "The server said no."))
        #expect(await app.emptyBin(ListingKey(account: "i1", mailbox: .trash)) == .failed)
        #expect(app.alert == .failed("The server said no."))
        #expect(app.toast?.text == "Trash was not emptied")
        // Only Trash and Spam empty.
        #expect(AppModel.bin(of: .inbox) == nil)
    }

    // MARK: Images in reader mode

    @Test func readerModeLeavesImagesOutUntilAConversationShowsThem() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        let thread = Nimbra.MailThread.ID(account: "g1", thread: "t1")
        let message = Message(from: SampleData.mira, to: [], date: .now, body: "")
        // On (the default): shown, loading as Preferences say (here: asked for).
        #expect(app.readerImagesShown(thread))
        #expect(!app.readerLoadsImages(message, in: thread))

        await app.setPreference(\.readerImages, false)
        #expect(!app.readingOptions.readerImages)
        #expect(!app.readerImagesShown(thread))
        #expect(!app.readerLoadsImages(message, in: thread))
        // Show images: this conversation's, loading at once.
        app.flipReaderImages(thread)
        #expect(app.readerImagesShown(thread))
        #expect(app.readerLoadsImages(message, in: thread))
        #expect(!app.readerImagesShown(Nimbra.MailThread.ID(account: "g1", thread: "t2")))
        // Settings changed again: no conversation kept otherwise.
        await app.setPreference(\.readerImages, true)
        #expect(app.readerImagesFlipped.isEmpty)
        #expect(engine.state.withLock { $0.preferences.readerImages })
    }

    // MARK: Badge for all folders

    @Test func theBadgeCountsAllFoldersWhenAsked() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.badge = 2
            $0.elsewhere["g1"] = 4
        }
        let app = Fixture.app(engine)
        (app.notifier as! FakeNotifier).status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        let notifier = app.notifier as! FakeNotifier

        await app.checkForNewMail(canAsk: false)
        #expect(!engine.calls.contains("countUnreadElsewhere g1"))

        // Turned on: counted at once, and the badge adds it.
        await app.setPreference(\.badgeAllFolders, true)
        #expect(engine.calls.contains("countUnreadElsewhere g1"))
        #expect(notifier.badge == 6)

        // Every check for mail counts again.
        engine.state.withLock { $0.elsewhere["g1"] = 1 }
        await app.checkForNewMail(canAsk: false)
        #expect(engine.calls.count { $0 == "countUnreadElsewhere g1" } == 2)
        await app.updateBadge()
        #expect(notifier.badge == 3)
    }

    // MARK: A draft changed elsewhere

    private func composing(_ state: DraftState) async -> (AppModel, FakeEngine, TestClock, Composer) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.draftStates["d1"] = state }
        let app = Fixture.app(engine)
        let clock = TestClock()
        app.clock = clock.clock
        await app.start()
        let composer = Composer(kind: .new, from: "g1")
        composer.draftID = "d1"
        composer.listedAs = Nimbra.MailThread.ID(account: "g1", thread: "th1")
        composer.inDraftsAt = clock.now
        app.composer = composer
        return (app, engine, clock, composer)
    }

    @Test func aDraftSentElsewhereSaysSoAndSavesAsANewDraft() async {
        let (app, engine, clock, composer) = await composing(.sentElsewhere)
        // Just saved: not asked yet.
        await app.checkDraft(composer)
        #expect(!engine.calls.contains { $0.hasPrefix("draftState") })

        clock.advance(by: .seconds(15))
        await app.checkDraft(composer)
        #expect(engine.calls.contains("draftState d1 th1"))
        #expect(composer.draftID == nil)
        #expect(composer.listedAs == nil)
        #expect(composer.isDirty)
        #expect(composer.notice == "This message was already sent from another device. Keep writing to save your changes as a new draft.")

        // Asked again no sooner than 15 seconds later.
        await app.checkDraft(composer)
        #expect(engine.calls.count { $0.hasPrefix("draftState") } == 1)
    }

    @Test func aDraftDeletedElsewhereSaysSo() async {
        let (app, _, clock, composer) = await composing(.deleted)
        clock.advance(by: .seconds(20))
        await app.checkDraft(composer)
        #expect(composer.draftID == nil)
        #expect(composer.notice == "This draft was deleted from another device. Keep writing to save it as a new draft.")
    }

    @Test func aDraftStillSavedOrUnknownChangesNothing() async {
        let (app, engine, clock, composer) = await composing(.saved)
        clock.advance(by: .seconds(20))
        await app.checkDraft(composer)
        #expect(composer.draftID == "d1")
        #expect(composer.notice == nil)
        // Offline tells nothing: asked again later.
        engine.fail("draftState", with: .Offline)
        clock.advance(by: .seconds(20))
        await app.checkDraft(composer)
        #expect(composer.draftID == "d1")
        #expect(composer.notice == nil)
    }
}
