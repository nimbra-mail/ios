import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// JMAP accounts (Fastmail first): the kind in the model, and Another address choosing an
/// API token for an address with a JMAP server.
@MainActor
struct JmapTests {
    private static let fastmail = JmapDiscovery(sessionUrl: "https://api.fastmail.com/jmap/session", fastmail: true)

    // MARK: The kind

    @Test func theEnginesJmapKindIsAJmapAccount() {
        let account = Account(NimbraCore.Account(id: "j1", email: "team@doccupine.com", kind: .jmap, isDefault: false, aliases: [
            NimbraCore.Alias(address: "hello@doccupine.com", name: "Doccupine", fromGmail: false, fromServer: true),
        ]))
        #expect(account.kind == .jmap)
        #expect(account.aliases == [Account.Alias(address: "hello@doccupine.com", name: "Doccupine", fromServer: true)])
        #expect(account.aliases[0].isListed)
        #expect(!Account.Alias(address: "typed@doccupine.com").isListed)
    }

    @Test func gmailAndJmapHaveLabelsAndTheOthersFolders() {
        #expect(Account.Kind.gmail.hasLabels)
        #expect(Account.Kind.jmap.hasLabels)
        #expect(!Account.Kind.imap.hasLabels)
        #expect(!Account.Kind.microsoft.hasLabels)
    }

    @Test func aFastmailAccountIsCalledFastmailAndAnotherJmapOneJmap() {
        // The engine says which JMAP accounts are on Fastmail's own server, a domain of
        // one's own whose mail Fastmail runs as well.
        let fastmail = Account(NimbraCore.Account(id: "j1", email: "team@doccupine.com", kind: .jmap, isDefault: false, aliases: [], fastmail: true))
        #expect(fastmail.isFastmail)
        #expect(String(localized: fastmail.providerLabel) == "Fastmail")

        let other = Account(NimbraCore.Account(id: "j2", email: "ana@fastmail.com", kind: .jmap, isDefault: false, aliases: []))
        #expect(!other.isFastmail)
        #expect(String(localized: other.providerLabel) == "JMAP")

        // Fastmail over IMAP stays an IMAP account.
        let imap = Account(NimbraCore.Account(id: "i1", email: "ana@fastmail.com", kind: .imap, isDefault: false, aliases: [], fastmail: true))
        #expect(!imap.isFastmail)
        #expect(String(localized: imap.providerLabel) == "IMAP")
    }

    @Test func theSampleMailKnowsFastmailsOwnDomainsWithoutTheNetwork() {
        #expect(SampleEngine.isFastmailAddress("ana@fastmail.com"))
        #expect(SampleEngine.isFastmailAddress(" Ana@FastMail.FM. "))
        #expect(!SampleEngine.isFastmailAddress("ana@notfastmail.com"))
        #expect(!SampleEngine.isFastmailAddress("fastmail.com"))
    }

    @Test func theEnginesFastmailFlagNamesTheProviderAtLaunch() async {
        let engine = FakeEngine(accounts: [
            NimbraCore.Account(id: "j1", email: "team@doccupine.com", kind: .jmap, isDefault: true, aliases: [], fastmail: true),
            NimbraCore.Account(id: "j2", email: "ana@example.org", kind: .jmap, isDefault: false, aliases: []),
        ])
        let app = Fixture.app(engine)
        await app.start()
        #expect(app.accounts.first { $0.id == "j1" }?.isFastmail == true)
        #expect(app.accounts.first { $0.id == "j2" }?.isFastmail == false)
    }

    @Test func aJmapAccountHasNoPushAndNoServerToWake() async {
        let jmap = NimbraCore.Account(id: "j1", email: "ana@fastmail.com", kind: .jmap, isDefault: true, aliases: [])
        let engine = FakeEngine(accounts: [jmap])
        let app = Fixture.app(engine)
        await app.start()
        #expect(app.serverHosts(of: ["j1"]).isEmpty)
        #expect(app.everyAccountMailboxes.contains(.important) == false)
    }

    // MARK: Another address

    @Test func aFastmailAddressAsksForAnAPITokenOnTheSampleEngine() async {
        let app = AppModel.sample(signedIn: false)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@fastmail.com"
        #expect(!setup.usesToken)
        await setup.lookUpJmap(with: app)
        #expect(setup.usesToken)
        #expect(setup.isFastmail)
        #expect(!setup.canSubmit)
        setup.password = "a password"
        #expect(!setup.canSubmit)
        setup.token = "fmu1-token"
        #expect(setup.canSubmit)

        // The sample mail signs in to nothing: the token is what was tried.
        await setup.submit(with: app)
        #expect(!setup.isDone)
        #expect(setup.notice == .refused(PasswordRefusal("The sample mail has no sign-in.")))
    }

    /// A server of another organization, listed for the address's domain: nothing is sent to
    /// it before a yes.
    @Test func anotherOrganizationsServerIsAskedAboutFirst() async {
        let engine = FakeEngine()
        engine.state.withLock {
            $0.jmap = JmapDiscovery(sessionUrl: "https://mail.elsewhere.example/session", fastmail: false, foreignHost: "mail.elsewhere.example")
        }
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@example.org"
        setup.password = "secret"
        await setup.submit(with: app)

        let host = ImapSetup.ForeignHost(asked: "example.org", name: "mail.elsewhere.example")
        #expect(setup.notice == .foreignHost(host))
        #expect(setup.confirmingHost == host)
        #expect(!setup.isDone)
        #expect(engine.state.withLock { $0.token } == nil)

        await setup.useForeignHost(host, with: app)
        #expect(setup.confirmingHost == nil)
        #expect(engine.calls.contains("addJmapPassword ana@example.org https://mail.elsewhere.example/session"))
        #expect(setup.isDone)
    }

    @Test func anAddressWithoutAJmapServerKeepsThePassword() async {
        let app = AppModel.sample(signedIn: false)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@example.org"
        await setup.lookUpJmap(with: app)
        #expect(!setup.usesToken)
        setup.password = "app-password"
        #expect(setup.canSubmit)
    }

    @Test func theTokenAddsAJmapAccountKnownAsFastmail() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.jmap = Self.fastmail }
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = " team@doccupine.com "
        await setup.lookUpJmap(with: app)
        #expect(setup.isFastmail)
        setup.token = "  fmu1-token\n"
        await setup.submit(with: app)

        #expect(setup.isDone)
        #expect(engine.calls.contains("addJmap team@doccupine.com https://api.fastmail.com/jmap/session"))
        #expect(!engine.calls.contains { $0.hasPrefix("addImap") || $0.hasPrefix("discover ") })
        #expect(engine.state.withLock { $0.token } == "fmu1-token")
        #expect(app.phase == .signedIn)
        let added = app.accounts.first { $0.id == "added" }
        #expect(added?.kind == .jmap)
        #expect(added?.isFastmail == true)

        // Listed again (as at the next launch), it is still Fastmail's.
        await app.reloadAccounts()
        #expect(app.accounts.first { $0.id == "added" }?.isFastmail == true)
    }

    @Test func anotherJmapServerSignsInWithThePasswordAsTyped() async {
        let engine = FakeEngine()
        engine.state.withLock {
            $0.jmap = JmapDiscovery(sessionUrl: "https://mail.example.org/.well-known/jmap", fastmail: false)
        }
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@example.org"
        await setup.lookUpJmap(with: app)
        #expect(setup.usesJmapPassword)
        #expect(!setup.usesToken)
        #expect(!setup.canSubmit)
        setup.password = " pass word "
        #expect(setup.canSubmit)
        await setup.submit(with: app)

        #expect(setup.isDone)
        #expect(engine.calls.contains("addJmapPassword ana@example.org https://mail.example.org/.well-known/jmap"))
        #expect(!engine.calls.contains { $0.hasPrefix("addImap") || $0.hasPrefix("addJmap ") })
        // A password is kept as typed, spaces and all.
        #expect(engine.state.withLock { $0.token } == " pass word ")

        // Use IMAP instead: the same password goes to the servers.
        let imap = ImapSetup()
        imap.email = "bo@example.org"
        await imap.lookUpJmap(with: app)
        imap.choosePassword()
        #expect(!imap.usesJmapPassword)
        #expect(!imap.usesToken)
    }

    @Test func signingInBeforeTheAddressWasAskedAboutTurnsToTheToken() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.jmap = Self.fastmail }
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "team@doccupine.com"
        setup.password = "fastmail password"
        await setup.submit(with: app)

        #expect(setup.notice == .useToken)
        #expect(setup.usesToken)
        #expect(!setup.isDone)
        #expect(!engine.calls.contains { $0.hasPrefix("addImap") || $0.hasPrefix("addJmap") })
    }

    @Test func aPasswordStaysAChoiceOverIMAP() async {
        let engine = FakeEngine()
        engine.state.withLock {
            $0.jmap = Self.fastmail
            $0.discovery = .servers(servers: MailServers(
                username: "ana@fastmail.com",
                imap: MailServer(host: "imap.fastmail.com", port: 993, security: .tls),
                smtp: MailServer(host: "smtp.fastmail.com", port: 465, security: .tls)
            ))
        }
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@fastmail.com"
        await setup.lookUpJmap(with: app)
        #expect(setup.usesToken)
        setup.choosePassword()
        #expect(!setup.usesToken)
        setup.password = "app-password"
        await setup.submit(with: app)

        #expect(setup.isDone)
        #expect(engine.calls.contains("addImap ana@fastmail.com imap.fastmail.com:993 smtp.fastmail.com:465 ana@fastmail.com"))
        #expect(!engine.calls.contains { $0.hasPrefix("addJmap") })
        #expect(app.accounts.first { $0.id == "added" }?.kind == .imap)
    }

    @Test func aRefusedTokenSaysWhyAndKeepsNothing() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.jmap = Self.fastmail }
        engine.fail("addJmapAccount", with: .Invalid(message: "That API token may not send mail. Give it Email submission access."))
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "team@doccupine.com"
        await setup.lookUpJmap(with: app)
        setup.token = "fmu1-token"
        await setup.submit(with: app)

        #expect(!setup.isDone)
        #expect(setup.notice == .refused(PasswordRefusal("That API token may not send mail. Give it Email submission access.")))
        #expect(app.accounts.isEmpty)
    }

    @Test func anotherAddressDropsTheTokenUntilItIsAskedAbout() async {
        let engine = FakeEngine()
        engine.state.withLock { $0.jmap = Self.fastmail }
        let app = Fixture.app(engine)
        await app.start()
        let setup = ImapSetup()
        setup.email = "ana@fastmail.com"
        await setup.lookUpJmap(with: app)
        #expect(setup.usesToken)
        setup.email = "ana@example.org"
        #expect(!setup.usesToken)
    }

    // MARK: Sign in again

    @Test func aNewTokenSignsAJmapAccountInAgain() async {
        let jmap = NimbraCore.Account(id: "j1", email: "ana@fastmail.com", kind: .jmap, isDefault: true, aliases: [], fastmail: true)
        let engine = FakeEngine(accounts: [jmap])
        let app = Fixture.app(engine)
        await app.start()
        app.signedOut.insert("j1")

        engine.fail("updateJmapToken", with: .Invalid(message: "Fastmail did not take that API token."))
        let refused = await app.updateJmapToken("j1", token: "revoked")
        #expect(refused == PasswordRefusal("Fastmail did not take that API token."))
        #expect(app.signedOut.contains("j1"))

        engine.fail("updateJmapToken", with: .SignedOut(accountId: "j1"))
        let signedOut = await app.updateJmapToken("j1", token: "revoked")
        #expect(signedOut == PasswordRefusal(String(localized: "The server did not take that API token. Check it, or make a new one.")))

        #expect(await app.updateJmapToken("j1", token: " fmu1-new ") == nil)
        #expect(engine.calls.contains("updateJmapToken j1"))
        #expect(engine.state.withLock { $0.token } == "fmu1-new")
        #expect(!app.signedOut.contains("j1"))
    }

    @Test func anotherJmapServersAccountSignsInAgainWithThePasswordAsTyped() async {
        let jmap = NimbraCore.Account(id: "j2", email: "ana@example.org", kind: .jmap, isDefault: true, aliases: [], jmapPassword: true)
        let engine = FakeEngine(accounts: [jmap])
        let app = Fixture.app(engine)
        await app.start()
        app.signedOut.insert("j2")

        engine.fail("updateJmapToken", with: .SignedOut(accountId: "j2"))
        let refused = await app.updateJmapToken("j2", token: "old")
        #expect(refused == PasswordRefusal(.signedOut(accountID: "j2")))

        #expect(await app.updateJmapToken("j2", token: " new pass ") == nil)
        #expect(engine.state.withLock { $0.token } == " new pass ")
        #expect(!app.signedOut.contains("j2"))
    }
}
