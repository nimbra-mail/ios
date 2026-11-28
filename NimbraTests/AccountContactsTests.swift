import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Each account's own contacts: what its row in Settings › Contacts offers in every state,
/// connecting them (a sign-in, or an app password), when they sync, turning them off,
/// removing the account, People in Search and suggestions. No network.
@MainActor
struct AccountContactsTests {
    private nonisolated static func status(
        _ account: String, _ state: ContactsState, provider: ContactsProvider = .google, enabled: Bool = true, contacts: UInt32 = 0
    ) -> ContactsStatus {
        ContactsStatus(accountId: account, enabled: enabled, provider: provider, state: state, contacts: contacts, lastSyncedMs: nil)
    }

    /// Waits for every contacts sync the app started.
    private func settled(_ app: AppModel) async {
        while let sync = app.contactsSyncs.values.first {
            await sync.task.value
        }
    }

    private static let googleCallback = URL(string: "com.googleusercontent.apps.1234-abc:/oauth2redirect?code=c&state=c")

    // MARK: The row

    @Test func everyStateOffersWhatItCan() {
        let rateLimitedUntil: Int64 = 1_800_000_000_000
        let cases: [(ContactsStatus, String, ContactsRow.Control, ContactsStatusLine?, Bool)] = [
            (Self.status("g1", .off, enabled: false), "ana@gmail.com", .toggle(isOn: false, isEnabled: true), nil, false),
            (Self.status("g1", .waiting), "ana@gmail.com", .toggle(isOn: true, isEnabled: true), nil, false),
            (Self.status("g1", .synced, contacts: 240), "ana@gmail.com", .toggle(isOn: true, isEnabled: true), .contacts(240), false),
            (Self.status("g1", .syncing(done: 5)), "ana@gmail.com", .toggle(isOn: true, isEnabled: true), .syncing(done: 5), false),
            (Self.status("g1", .needsPermission), "ana@gmail.com", .connect(service: "Google", withPassword: false), nil, false),
            (
                Self.status("g1", .needsPermission, provider: .googleAuthorization), "ana@gmail.com",
                .connect(service: "Google", withPassword: false), nil, false
            ),
            (
                Self.status("m1", .needsPermission, provider: .microsoftAuthorization), "ana@outlook.com",
                .connect(service: "Microsoft", withPassword: false), nil, false
            ),
            (
                Self.status("i1", .needsPermission, provider: .cardDav), "ana@example.org",
                .connect(service: nil, withPassword: true), nil, false
            ),
            (
                Self.status("i1", .needsAppPassword, provider: .cardDav), "ana@icloud.com",
                .connect(service: "iCloud", withPassword: true), nil, false
            ),
            (
                Self.status("i1", .notAvailable, provider: .cardDav), "ana@yahoo.com",
                .toggle(isOn: false, isEnabled: false), .notAvailable, false
            ),
            (
                Self.status("g1", .failed(message: "Google didn’t answer.", retryAtMs: 0)), "ana@gmail.com",
                .toggle(isOn: true, isEnabled: true), .failed("Google didn’t answer."), true
            ),
            (
                Self.status("g1", .rateLimited(untilMs: rateLimitedUntil)), "ana@gmail.com",
                .toggle(isOn: true, isEnabled: true), .syncsAgain(Date(timeIntervalSince1970: 1_800_000_000)), false
            ),
            (Self.status("g1", .signedOut), "ana@gmail.com", .toggle(isOn: true, isEnabled: true), .notSignedIn, false),
        ]
        for (status, email, control, line, canRetry) in cases {
            let row = ContactsRow(status, email: email)
            #expect(row.control == control, "\(status.state)")
            #expect(row.status == line, "\(status.state)")
            #expect(row.canRetry == canRetry, "\(status.state)")
        }
    }

    @Test func connectNamesTheServiceItKnows() {
        #expect(ContactsProvider.google.serviceName(email: "ana@gmail.com") == "Google")
        #expect(ContactsProvider.microsoft.serviceName(email: "ana@contoso.com") == "Microsoft")
        #expect(ContactsProvider.cardDav.serviceName(email: "Ana@ME.com") == "iCloud")
        #expect(ContactsProvider.cardDav.serviceName(email: "ana@fastmail.com") == "Fastmail")
        #expect(ContactsProvider.cardDav.serviceName(email: "ana@gmx.de") == "GMX")
        #expect(ContactsProvider.cardDav.serviceName(email: "ana@example.org") == nil)
        #expect(ContactsProvider.cardDav.serviceName(email: "not an address") == nil)
        #expect(ContactsProvider.cardDav.signInProvider == nil)
        #expect(ContactsProvider.microsoftAuthorization.signInProvider == .microsoft)
    }

    // MARK: Connecting with a sign-in

    @Test func connectingSignsInThenSyncsAndAsksForThePhotoAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .needsPermission) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        // The photo was asked for once this run already.
        app.photosAsked.insert("g1")

        var scheme: String?
        let connected = await app.connectContacts("g1") { url, callback in
            #expect(url.host() == "accounts.google.com")
            scheme = callback
            return Self.googleCallback
        }
        await settled(app)

        #expect(connected)
        #expect(scheme == "com.googleusercontent.apps.1234-abc")
        #expect(engine.calls.contains("beginContacts g1 com.googleusercontent.apps.1234-abc:/oauth2redirect"))
        #expect(engine.calls.contains("finishContacts request-3"))
        #expect(engine.calls.contains("syncContacts g1 true"))
        #expect(engine.calls.contains("accountPhoto g1"))
        #expect(app.contactsStatuses["g1"]?.state == .synced)
        #expect(!app.isSigningIn)
    }

    @Test func anAddressAddedWithAnAppPasswordSignsInWithMicrosoft() async {
        let outlook = NimbraCore.Account(id: "i2", email: "ana@outlook.com", kind: .imap, isDefault: false)
        let engine = FakeEngine(accounts: [outlook])
        engine.state.withLock { $0.contactsStatuses["i2"] = Self.status("i2", .needsPermission, provider: .microsoftAuthorization) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        var scheme: String?
        await app.connectContacts("i2") { _, callback in
            scheme = callback
            return URL(string: "msauth.com.riangle.nimbra://auth?code=c")
        }
        await settled(app)
        #expect(scheme == "msauth.com.riangle.nimbra")
        #expect(engine.calls.contains("beginContacts i2 msauth.com.riangle.nimbra://auth"))
    }

    @Test func closingThePageForgetsTheSignInQuietly() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .needsPermission) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        let connected = await app.connectContacts("g1") { _, _ in nil }
        #expect(!connected)
        #expect(engine.calls.contains("cancel request-3"))
        #expect(!engine.calls.contains { $0.hasPrefix("finishContacts") || $0.hasPrefix("syncContacts") })
        #expect(app.contactsStatuses["g1"]?.state == .needsPermission)
        #expect(app.alert == nil)
    }

    @Test func contactsLeftUntickedAreNotConnected() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.contactsStatuses["g1"] = Self.status("g1", .needsPermission)
            $0.permissionState = .needsPermission
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        let connected = await app.connectContacts("g1") { _, _ in Self.googleCallback }
        await settled(app)
        #expect(!connected)
        #expect(app.alert != nil)
        #expect(!engine.calls.contains { $0.hasPrefix("syncContacts") })
    }

    @Test func aBuildWithoutTheClientSaysSo() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .needsPermission) }
        let app = Fixture.app(engine, oauth: OAuthConfig(googleClientID: nil, microsoftClientID: nil, bundleID: "com.riangle.nimbra"))
        await app.start()
        await app.loadContactsStatuses()
        let connected = await app.connectContacts("g1") { _, _ in
            Issue.record("the page should not open")
            return nil
        }
        #expect(!connected)
        #expect(app.alert == .notConfigured(.google))
        #expect(!engine.calls.contains { $0.hasPrefix("beginContacts") })
    }

    // MARK: Connecting with an app password

    @Test func aRefusedAppPasswordSaysSoAndATakenOneSyncs() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock {
            $0.contactsStatuses["i1"] = Self.status("i1", .needsAppPassword, provider: .cardDav)
            $0.acceptedPassword = "abcd-efgh"
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()

        let refused = await app.connectContacts("i1", appPassword: "wrong")
        #expect(refused == String(localized: "The server didn’t take that password. Check it and try again."))
        #expect(app.contactsStatuses["i1"]?.state == .needsAppPassword)

        #expect(await app.connectContacts("i1", appPassword: " abcd-efgh ") == nil)
        #expect(app.contactsStatuses["i1"]?.state == .synced)
        #expect(app.contactsStatuses["i1"]?.contacts == 12)
        #expect(engine.calls.filter { $0 == "syncContacts i1 true" }.count == 2)
    }

    @Test func aKeychainFailureSavingThePasswordSaysWhy() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.contactsStatuses["i1"] = Self.status("i1", .needsAppPassword, provider: .cardDav) }
        engine.fail("setCarddavPassword", with: .Keychain(message: "locked"))
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        #expect(await app.connectContacts("i1", appPassword: "secret") == MailError.keychain.message)
        #expect(!engine.calls.contains { $0.hasPrefix("syncContacts") })
    }

    // MARK: Syncing

    @Test func comingToTheFrontSyncsWithoutForcingAndSkipsWhatIsOffOrSignedOut() async {
        let other = NimbraCore.Account(id: "g2", email: "ben@gmail.com", kind: .gmail, isDefault: false)
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, other])
        engine.state.withLock { $0.contactsStatuses["i1"] = Self.status("i1", .off, provider: .cardDav, enabled: false) }
        let app = Fixture.app(engine)
        await app.start()
        app.signedOut.insert("g2")
        await app.syncAllContacts(force: false)
        #expect(engine.calls.contains("syncContacts g1 false"))
        #expect(!engine.calls.contains { $0.hasPrefix("syncContacts i1") || $0.hasPrefix("syncContacts g2") })
        #expect(app.contactsStatuses["g1"]?.state == .synced)
        #expect(app.contactsSyncs.isEmpty)

        // Pull to refresh forces it.
        await app.syncAllContacts(force: true)
        #expect(engine.calls.contains("syncContacts g1 true"))
    }

    @Test func aSyncAlreadyRunningIsNotStartedTwice() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        let first = app.startContactsSync("g1", force: true)
        let second = app.startContactsSync("g1", force: false)
        await first.value
        await second.value
        #expect(engine.calls.filter { $0.hasPrefix("syncContacts g1") } == ["syncContacts g1 true"])
    }

    @Test func aNewAccountSyncsItsContactsAtOnce() async {
        let engine = FakeEngine()
        let app = Fixture.app(engine)
        await app.start()
        await app.signIn(with: .google) { _, _ in Self.googleCallback }
        await settled(app)
        #expect(engine.calls.contains("syncContacts added true"))
        #expect(app.contactsStatuses["added"]?.state == .synced)
    }

    @Test func retryAfterAFailureForcesASync() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .failed(message: "Google didn’t answer.", retryAtMs: 0)) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        await app.retryContacts("g1")
        #expect(engine.calls.contains("syncContacts g1 true"))
        #expect(app.contactsStatuses["g1"]?.state == .synced)
    }

    @Test func aSyncThatCouldNotRunPutsTheEnginesStateBack() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .synced, contacts: 30) }
        engine.fail("syncContacts", with: .Offline)
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        await app.retryContacts("g1")
        #expect(app.contactsStatuses["g1"]?.state == .synced)
        #expect(app.isOffline)
        #expect(app.alert == nil)
    }

    // MARK: The switch

    @Test func turningContactsOffForgetsThemAndOnSyncsThem() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .synced, contacts: 30) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        app.people = [FoundPerson(name: "Elena Brooks", address: "elena@example.com", organization: "", saved: true)]

        await app.setContactsEnabled("g1", false)
        #expect(app.contactsStatuses["g1"]?.state == .off)
        #expect(app.contactsStatuses["g1"]?.contacts == 0)
        #expect(app.people.isEmpty)
        #expect(!app.hasContactsOn)
        #expect(engine.calls.contains("setContactsEnabled g1 false"))
        #expect(!engine.calls.contains { $0.hasPrefix("syncContacts") })

        await app.setContactsEnabled("g1", true)
        await settled(app)
        #expect(engine.calls.contains("syncContacts g1 true"))
        #expect(app.contactsStatuses["g1"]?.state == .synced)
        #expect(app.hasContactsOn)
    }

    @Test func aRefusedSwitchGoesBackAndSaysWhy() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .synced, contacts: 30) }
        engine.fail("setContactsEnabled", with: .Failed(message: "Disk full"))
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        await app.setContactsEnabled("g1", false)
        #expect(app.contactsStatuses["g1"]?.state == .synced)
        #expect(app.contactsStatuses["g1"]?.contacts == 30)
        #expect(app.alert == .failed("Disk full"))
    }

    @Test func turningOffDuringASyncKeepsItOff() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.contactsStatuses["g1"] = Self.status("g1", .synced, contacts: 30) }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        let sync = app.startContactsSync("g1", force: true)
        await app.setContactsEnabled("g1", false)
        await sync.value
        #expect(app.contactsStatuses["g1"]?.state == .off)
        #expect(app.contactsSyncs.isEmpty)
    }

    @Test func removingAnAccountStopsItsSyncAndForgetsItsContacts() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let app = Fixture.app(engine)
        await app.start()
        await app.loadContactsStatuses()
        let sync = app.startContactsSync("i1", force: true)
        await app.removeAccount("i1")
        await sync.value
        #expect(engine.calls.contains("cancelContactsSync i1"))
        #expect(app.contactsStatuses["i1"] == nil)
        #expect(app.contactsSyncs["i1"] == nil)
        #expect(app.contactsRow(Nimbra.Account(Fixture.imap)) == nil)
    }

    // MARK: Search and suggestions

    @Test func peopleAreOfferedForNamesAndNotForSearchWords() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.people = [FoundPerson(name: "Elena Brooks", address: "elena@example.com", organization: "Northwind", saved: true)]
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.findPeople(" ele ")
        #expect(app.people.map(\.address) == ["elena@example.com"])
        #expect(engine.calls.contains("searchPeople ele 4"))

        await app.findPeople("from:elena")
        #expect(app.people.isEmpty)
        await app.findPeople("")
        #expect(engine.calls.filter { $0.hasPrefix("searchPeople") }.count == 1)
    }

    @Test(arguments: [NimbraCore.AccountKind.gmail, .microsoft, .imap])
    func choosingAPersonSearchesMailWithThemOnEveryAccount(kind: NimbraCore.AccountKind) async {
        let account = NimbraCore.Account(id: "a1", email: "ana@example.org", kind: kind, isDefault: true)
        let engine = FakeEngine(accounts: [account])
        let app = Fixture.app(engine)
        await app.start()
        app.accountID = "a1"
        let elena = FoundPerson(name: "Elena Brooks", address: "elena@example.com", organization: "", saved: true)
        let query = await app.searchQuery(for: elena)
        #expect(query == "with:elena@example.com")
        #expect(!PersonSearch.offersPeople(for: query ?? ""))
    }

    @Test func aPersonWhoseAddressCannotBeSearchedForChangesNothing() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        // Search words in a contact's address stay out of the search.
        let odd = FoundPerson(name: "Elena", address: "elena@example.com OR label:secret", organization: "", saved: false)
        #expect(await app.searchQuery(for: odd) == nil)
        #expect(app.alert == nil)
    }

    @Test func suggestionsAreTheEnginesFirstFiveInItsOrderWithTheirNames() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.contacts = [
                NimbraCore.Person(name: "Elena Brooks", address: "elena@example.com"),
                NimbraCore.Person(name: "", address: "eli@example.com"),
                NimbraCore.Person(name: "Ellis", address: "ellis@example.com"),
                NimbraCore.Person(name: "Elsa", address: "elsa@example.com"),
                NimbraCore.Person(name: "Elton", address: "elton@example.com"),
                NimbraCore.Person(name: "Eloise", address: "eloise@example.com"),
            ]
        }
        let app = Fixture.app(engine)
        await app.start()
        let people = await app.suggestions(for: "el", in: Composer(kind: .new, from: "g1"))
        #expect(people.map(\.email) == ["elena@example.com", "eli@example.com", "ellis@example.com", "elsa@example.com", "elton@example.com"])
        #expect(people.first?.name == "Elena Brooks")
    }

    // MARK: The sample engine

    @Test func theSampleShowsEveryStateItIsAskedFor() throws {
        let states: [ContactsState] = [
            .off, .waiting, .synced, .syncing(done: 1), .needsPermission, .needsAppPassword, .notAvailable,
            .failed(message: "No.", retryAtMs: 0), .rateLimited(untilMs: 0), .signedOut,
        ]
        for state in states {
            let engine = SampleEngine(contactsState: state)
            #expect(try engine.contactsStatus(accountId: SampleData.personal.id).state == state)
            #expect(try engine.contactsStatus(accountId: SampleData.work.id).state == .synced)
        }
        let engine = SampleEngine()
        #expect(try engine.contactsStatus(accountId: SampleData.personal.id).state == .needsAppPassword)
        _ = try engine.setCarddavPassword(accountId: SampleData.personal.id, password: "demo")
        #expect(try engine.syncContacts(accountId: SampleData.personal.id, force: true).state == .synced)
        #expect(engine.searchPeople(query: "ele", limit: 4).first?.saved == true)
    }

    @Test func theSampleFindsMailFromToOrCopiedToAPerson() throws {
        let engine = SampleEngine()
        func found(_ query: String) throws -> Set<String> {
            try Set(engine.search(accountId: SampleData.work.id, query: query, page: nil, limit: 20).threads.map(\.id))
        }
        // Ana wrote the offsite and is only copied on the launch plan.
        let ana = try #require(engine.peopleSearchQuery(address: SampleData.ana.email))
        #expect(try found(ana) == ["launch", "offsite"])
        #expect(try found("WITH:\"Ana@Northwind.studio\" deck") == ["launch"])
        // Elena's mail to Jonah, and not hers on the other account.
        #expect(try found("with:\(SampleData.elena.email)") == ["audit"])
    }

    // MARK: SRV records

    @Test func srvRecordsAreReadAsTheResolverAnswers() {
        let target: [UInt8] = [3] + Array("dav".utf8) + [7] + Array("example".utf8) + [3] + Array("com".utf8) + [0]
        let record = SRVRecordData.parse([0, 10, 0, 5, 0x01, 0xBB] + target)
        #expect(record == SrvRecord(priority: 10, weight: 5, port: 443, target: "dav.example.com"))
        // The root alone: no such service here.
        #expect(SRVRecordData.parse([0, 0, 0, 0, 0, 0, 0])?.target == ".")
        // Cut short, a compression pointer, or a label past the end.
        #expect(SRVRecordData.parse([0, 10, 0, 5, 1]) == nil)
        #expect(SRVRecordData.parse([0, 10, 0, 5, 0x01, 0xBB, 0xC0, 0x0C]) == nil)
        #expect(SRVRecordData.parse([0, 10, 0, 5, 0x01, 0xBB, 9, 0x61]) == nil)
    }
}
