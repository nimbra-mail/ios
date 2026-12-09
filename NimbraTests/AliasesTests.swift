import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Send as: an account's aliases in From, in what is sent and saved, in answers and
/// reopened drafts, added, removed and listed by Gmail, and counted as the user's own.
@MainActor
struct AliasesTests {
    private static let info = NimbraCore.Alias(address: "info@example.com", name: "Ana Info", fromGmail: true)

    // MARK: From

    @Test func anAliasGoesOutInFromWithItsName() {
        let composer = Composer(kind: .new, from: "g1")
        #expect(composer.outgoing.from == nil)
        composer.alias = Account.Alias(Self.info)
        #expect(composer.outgoing.from == NimbraCore.Person(name: "Ana Info", address: "info@example.com"))
    }

    @Test func anotherAddressOfTheSameAccountKeepsTheDraft() async throws {
        let (app, engine) = await started()
        let composer = Composer(kind: .new, from: "g1")
        composer.draftID = "d1"
        app.present(composer)
        let alias = try! #require(app.accounts.first?.aliases.first)
        await app.setFrom("g1", alias: alias, for: composer)
        #expect(composer.alias == alias)
        #expect(composer.draftID == "d1")
        #expect(!engine.calls.contains { $0.hasPrefix("deleteDraft") })
        await app.setFrom("g1", for: composer)
        #expect(composer.alias == nil)
    }

    @Test func anotherAccountTakesItsAliasAlong() async throws {
        let engine = FakeEngine(accounts: [Self.gmailWithAlias, Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        let composer = Composer(kind: .new, from: "i1")
        app.present(composer)
        let alias = Account.Alias(Self.info)
        await app.setFrom("g1", alias: alias, for: composer)
        #expect(composer.from == "g1")
        #expect(composer.alias == alias)
        await app.setFrom("i1", for: composer)
        #expect(composer.alias == nil)
    }

    // MARK: Answers and drafts

    @Test func anAnswerStartsFromTheAliasItWasSentTo() async throws {
        let (app, engine) = await started()
        engine.state.withLock {
            $0.start = DraftStart(
                subject: "Re: Hi", to: ["mira@example.com"], cc: [], bcc: [], quoted: nil, kept: [],
                reply: ReplyRef(threadId: "t1", messageId: "<m1@x>"), signature: nil, from: "INFO@example.com"
            )
        }
        await app.startAnswer(.reply, to: MailThread.ID(account: "g1", thread: "t1"))
        let composer = try! #require(app.composer)
        #expect(composer.alias?.address == "info@example.com")
        #expect(composer.outgoing.from?.address == "info@example.com")
    }

    @Test func anAnswerToTheAccountsOwnAddressStartsFromIt() async throws {
        let (app, engine) = await started()
        engine.state.withLock {
            $0.start = DraftStart(
                subject: "Re: Hi", to: ["mira@example.com"], cc: [], bcc: [], quoted: nil, kept: [],
                reply: nil, signature: nil, from: "ana@gmail.com"
            )
        }
        await app.startAnswer(.reply, to: MailThread.ID(account: "g1", thread: "t1"))
        #expect(try #require(app.composer).alias == nil)
    }

    @Test func aDraftReopensFromItsAlias() async throws {
        let (app, engine) = await started()
        engine.state.withLock {
            $0.draft = DraftMessage(
                id: "d1", threadId: "t5", to: "a@b.co", cc: "", bcc: "", subject: "Hi", body: "x", quoted: nil,
                html: "<div>x</div>", attachments: [], reply: nil,
                from: NimbraCore.Person(name: "Ana Info", address: "info@example.com")
            )
        }
        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t5"))
        #expect(try #require(app.composer).alias?.address == "info@example.com")
    }

    // MARK: Settings

    @Test func anAddedAddressIsOfferedAndARefusalSaysWhy() async throws {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        #expect(await app.addAlias("nope", name: "", to: "i1") == .refused("That is not an email address."))
        #expect(app.alert == nil)
        #expect(await app.addAlias(" hello@example.org ", name: " Ana ", to: "i1") == .added)
        #expect(engine.calls.contains("addAlias i1 hello@example.org Ana"))
        #expect(app.accounts.first?.aliases == [Account.Alias(address: "hello@example.org", name: "Ana")])
    }

    @Test func aRemovedAliasLeavesTheComposerOnTheAccountsAddress() async throws {
        let engine = FakeEngine(accounts: [Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        _ = await app.addAlias("hello@example.org", name: "", to: "i1")
        let composer = Composer(kind: .new, from: "i1")
        composer.alias = app.accounts.first?.aliases.first
        app.present(composer)
        await app.removeAlias("hello@example.org", from: "i1")
        #expect(app.accounts.first?.aliases.isEmpty == true)
        #expect(composer.alias == nil)
    }

    @Test func gmailsSendMailAsAddressesComeIn() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { $0.gmailAliases["g1"] = [Self.info] }
        let app = Fixture.app(engine)
        await app.start()
        await app.refreshListedAliases()
        #expect(app.accounts.first { $0.id == "g1" }?.aliases == [Account.Alias(Self.info)])
        // Only Gmail accounts are asked.
        #expect(!engine.calls.contains("refreshAliases i1"))
    }

    // MARK: The user's own

    @Test func anAliasIsTheUsersOwn() async throws {
        let (app, _) = await started()
        #expect(app.isOwnAddress("INFO@example.com"))
        #expect(app.ownAddresses == ["ana@gmail.com", "info@example.com"])
        #expect(MailThread.shownFrom(Person(name: "", email: "info@example.com"), own: app.ownAddresses, drafts: false) == String(localized: "Me"))
    }

    // MARK: Gmail's Send mail as

    @Test func aNewMessageStartsFromGmailsDefaultAddressWithItsSignature() async throws {
        let (app, engine) = await gmailSendAs()
        try engine.setAliasSignature(accountId: "g1", address: "desk@example.com", followAccount: false, signatureId: "s2")
        await app.compose()
        let composer = try #require(app.composer)
        #expect(composer.alias?.address == "desk@example.com")
        #expect(composer.signature?.id == "s2")
    }

    @Test func anotherAddressOfTheSameAccountTakesItsSignature() async throws {
        let (app, engine) = await gmailSendAs()
        try engine.setAliasSignature(accountId: "g1", address: "desk@example.com", followAccount: false, signatureId: nil)
        let composer = Composer(kind: .new, from: "g1")
        composer.signature = Composer.Signature(id: "s1", html: "<div>Ana</div>")
        app.present(composer)
        let desk = try #require(app.account("g1")?.alias("desk@example.com"))
        await app.setFrom("g1", alias: desk, for: composer)
        #expect(composer.signature == nil)
        await app.setFrom("g1", for: composer)
        #expect(composer.signature?.id == "s1")
        // One chosen in the composer stays.
        composer.signature = Composer.Signature(id: "s2", html: "<div>Short</div>")
        let info = try #require(app.account("g1")?.alias("info@example.com"))
        await app.setFrom("g1", alias: info, for: composer)
        #expect(composer.signature?.id == "s2")
    }

    @Test func anAddressChoosesItsSignatureAndTakesGmailsIn() async throws {
        let (app, engine) = await gmailSendAs()
        await app.loadSignatures("g1")
        let account = try #require(app.account("g1"))
        #expect(account.replyTo == "hello@example.com")
        #expect(account.alias("desk@example.com")?.unaligned == true)
        #expect(await app.addressSignature("desk@example.com", in: account) == .accountDefault)
        #expect(await app.addressSignature("ana@gmail.com", in: account) == .signature("s1"))

        await app.setAddressSignature(.signature("s2"), for: "desk@example.com", in: account)
        #expect(await app.addressSignature("desk@example.com", in: account) == .signature("s2"))
        // The account's own address sets the account's default.
        await app.setAddressSignature(.none, for: "ana@gmail.com", in: account)
        #expect(engine.calls.contains("setDefaultSignature g1 none"))

        await app.importGmailSignature(for: "desk@example.com", in: "g1")
        let taken = try #require(app.signatures["g1"]?.last)
        #expect(app.account("g1")?.alias("desk@example.com")?.gmailSignature == false)
        #expect(await app.addressSignature("desk@example.com", in: try #require(app.account("g1"))) == .signature(taken.id))
    }

    // MARK: Helpers

    /// A Gmail account whose Gmail settings send new messages from desk@ (on another
    /// domain, with a reply-to and a signature in Gmail), with two signatures.
    private func gmailSendAs() async -> (AppModel, FakeEngine) {
        let desk = NimbraCore.Alias(
            address: "desk@example.com", name: "Desk", fromGmail: true, fromServer: false, relay: "",
            replyTo: "help@example.com", gmailDefault: true, gmailSignature: true, unaligned: true
        )
        let account = NimbraCore.Account(
            id: "g1", email: "ana@gmail.com", kind: .gmail, isDefault: true, aliases: [Self.info, desk],
            replyTo: "hello@example.com", gmailSignature: true
        )
        let engine = FakeEngine(accounts: [account])
        engine.state.withLock {
            $0.signatures["g1"] = [
                SignatureInfo(id: "s1", accountId: "g1", name: "Work", html: "<div>Ana</div>", isDefault: true),
                SignatureInfo(id: "s2", accountId: "g1", name: "Short", html: "<div>Short</div>", isDefault: false),
            ]
        }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        return (app, engine)
    }


    private static let gmailWithAlias = NimbraCore.Account(
        id: "g1", email: "ana@gmail.com", kind: .gmail, isDefault: true, aliases: [info]
    )

    private func started() async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Self.gmailWithAlias])
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        return (app, engine)
    }
}
