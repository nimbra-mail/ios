import Contacts
import Foundation
import NimbraCore
import Testing
@testable import Nimbra

@MainActor
struct SystemContactsTests {
    private static func card(_ identifier: String, _ addresses: String..., thumbnail: Data? = nil) -> SystemContact {
        SystemContact(
            identifier: identifier, name: "Person \(identifier)", given: "Person", family: identifier, nickname: "", organization: "",
            emails: addresses.map { ContactEmail(address: $0, label: "Work") }, thumbnail: thumbnail, isMe: false
        )
    }

    /// Contacts on their own, with a fake engine and the test's clock.
    private static func contacts(
        _ source: FakeContactSource, clock: TestClock = TestClock()
    ) -> (contacts: SystemContacts, engine: FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let contacts = SystemContacts(source: source, clock: clock.clock, isOn: true)
        contacts.attach(EngineHost(engine: engine, oauth: Fixture.oauth))
        return (contacts, engine)
    }

    // MARK: Access

    @Test(arguments: [
        (.notDetermined, .notDetermined, false),
        (.authorized, .authorized, true),
        (.limited, .limited, true),
        (.denied, .denied, false),
        (.restricted, .restricted, false),
    ] as [(CNAuthorizationStatus, ContactsAccess, Bool)])
    func accessFollowsWhatIOSAllows(status: CNAuthorizationStatus, access: ContactsAccess, canRead: Bool) {
        #expect(ContactsAccess(status) == access)
        #expect(ContactsAccess(status).canRead == canRead)
    }

    @Test(.timeLimit(.minutes(1)))
    func theLaunchNeverAsksForAccessAndForgetsCardsNotAllowed() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .notDetermined, cards: [Self.card("1", "ben@example.com")])
        let app = Fixture.app(engine, contacts: source, appleContactsOn: true)
        await app.start()

        let keeping = Task { await app.keepSystemContactsCurrent() }
        #expect(await eventually { engine.calls.contains("clearSystemContacts") })
        keeping.cancel()
        await keeping.value

        #expect(source.requests == 0)
        #expect(source.reads == 0)
        #expect(app.systemContacts.access == .notDetermined)
    }

    @Test func turningItOnAsksIOSOnceAndReadsWhatWasAllowed() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let source = FakeContactSource(status: .notDetermined, cards: [Self.card("1", "ben@example.com")])
        source.state.withLock { $0.answer = .limited }
        let app = Fixture.app(engine, contacts: source)
        await app.start()
        #expect(!app.systemContacts.isOn)

        await app.setSystemContactsOn(true)

        #expect(app.systemContacts.isOn)

        #expect(source.requests == 1)
        #expect(app.systemContacts.access == .limited)
        #expect(engine.state.withLock { $0.systemContacts.map(\.identifier) } == ["1"])
        #expect(app.systemContacts.kept == 1)
    }

    @Test func refusedAccessLeavesItOffAndReadsNothing() async {
        let source = FakeContactSource(status: .notDetermined, cards: [Self.card("1", "ben@example.com")])
        source.state.withLock { $0.answer = .denied }
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let contacts = SystemContacts(source: source)
        contacts.attach(EngineHost(engine: engine, oauth: Fixture.oauth))

        await contacts.setOn(true)

        #expect(source.requests == 1)
        #expect(contacts.access == .denied)
        #expect(!contacts.isOn)
        #expect(contacts.problem == .notAllowed)
        #expect(source.reads == 0)
        #expect(!engine.calls.contains("setSystemContacts"))

        // Refused, it cannot be turned on, and iOS is not asked again.
        await contacts.setOn(true)
        #expect(!contacts.isOn)
        #expect(source.requests == 1)
    }

    // MARK: Syncing

    @Test(.timeLimit(.minutes(1)))
    func theAccountsAddressesMarkTheUsersOwnCard() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let source = FakeContactSource(
            status: .authorized,
            cards: [Self.card("me", " ANA@gmail.com ", "ana@home.example"), Self.card("ben", "ben@example.com")]
        )
        let app = Fixture.app(engine, contacts: source, appleContactsOn: true)
        await app.start()

        let keeping = Task { await app.keepSystemContactsCurrent() }
        #expect(await eventually { engine.state.withLock { !$0.systemContacts.isEmpty } })
        keeping.cancel()
        await keeping.value

        let handed = engine.state.withLock { $0.systemContacts }
        #expect(handed.map(\.isMe) == [true, false])
        #expect(handed.first?.emails.first?.address == "ANA@gmail.com")
        #expect(source.state.withLock { $0.myAddresses.first } == Set(["ana@gmail.com", "ana@example.org"]))
    }

    @Test(.timeLimit(.minutes(1)))
    func syncsAskedForDuringARunAreOneMoreRead() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (started, starting) = AsyncStream.makeStream(of: Int.self)
        source.state.withLock { $0.readStarted = starting }
        source.hold()
        let (contacts, engine) = Self.contacts(source)

        let first = Task { await contacts.sync() }
        var reads = started.makeAsyncIterator()
        _ = await reads.next()
        let second = Task { await contacts.sync() }
        let third = Task { await contacts.sync() }
        #expect(await eventually { contacts.syncAgain })
        await Task.yield()
        #expect(contacts.isSyncing)
        source.release()
        await first.value
        await second.value
        await third.value

        #expect(source.reads == 2)
        #expect(engine.calls == ["setSystemContacts 1", "setSystemContacts 1"])
        #expect(contacts.isSyncing == false)
    }

    @Test(.timeLimit(.minutes(1)))
    func aBurstOfChangesIsReadOnceTheStoreIsQuiet() async {
        let clock = TestClock()
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source, clock: clock)

        contacts.storeChanged()
        contacts.storeChanged()
        contacts.storeChanged()
        #expect(await eventually { clock.sleeping == 1 })
        clock.advance(by: .seconds(1))
        contacts.storeChanged()
        #expect(await eventually { clock.sleeping == 1 })
        clock.advance(by: .seconds(1))
        #expect(source.reads == 0)

        clock.advance(by: SystemContacts.settleTime)
        await contacts.settled()

        #expect(source.reads == 1)
        #expect(engine.calls == ["setSystemContacts 1"])
    }

    @Test(arguments: [CNAuthorizationStatus.denied, .restricted])
    func accessTakenAwayForgetsTheCardsOnce(status: CNAuthorizationStatus) async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source)
        await contacts.sync()
        #expect(engine.state.withLock { $0.systemContacts.count } == 1)

        source.set(status)
        await contacts.sync()
        await contacts.sync()

        #expect(contacts.access == ContactsAccess(status))
        #expect(engine.calls == ["setSystemContacts 1", "clearSystemContacts"])
        #expect(engine.state.withLock { $0.systemContacts }.isEmpty)
        #expect(contacts.kept == 0)
        #expect(source.reads == 1)
    }

    @Test func accessTakenAwayDuringAReadKeepsNothingOfIt() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        source.state.withLock { $0.statusDuringRead = .denied }
        let (contacts, engine) = Self.contacts(source)

        await contacts.sync()

        #expect(source.reads == 1)
        #expect(engine.calls == ["clearSystemContacts"])
    }

    @Test func accessGivenAgainAfterAClearReadsAndForgetsAgainLater() async {
        let source = FakeContactSource(status: .denied, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source)
        await contacts.sync()
        source.set(.authorized)
        await contacts.sync()
        source.set(.denied)
        await contacts.sync()

        #expect(engine.calls == ["clearSystemContacts", "setSystemContacts 1", "clearSystemContacts"])
    }

    @Test func aFailedWriteIsTriedAgainOnTheNextSync() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, engine) = Self.contacts(source)
        engine.fail("setSystemContacts", with: .Invalid(message: "Disk full."))

        await contacts.sync()
        #expect(contacts.kept == nil)
        await contacts.sync()

        #expect(engine.calls == ["setSystemContacts 1", "setSystemContacts 1"])
        #expect(contacts.kept == 1)
    }

    @Test func picturesAreLookedUpAgainOnlyWhenTheCardsChanged() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let (contacts, _) = Self.contacts(source)
        var changes = 0
        contacts.changed = { _ in changes += 1 }

        await contacts.sync()
        await contacts.sync()
        #expect(changes == 1)

        source.state.withLock { $0.cards.append(Self.card("2", "cleo@example.com")) }
        await contacts.sync()
        #expect(changes == 2)

        source.set(.denied)
        await contacts.sync()
        #expect(changes == 3)
    }

    @Test func noEngineYetReadsNothing() async {
        let source = FakeContactSource(status: .authorized, cards: [Self.card("1", "ben@example.com")])
        let contacts = SystemContacts(source: source)

        await contacts.sync()

        #expect(source.reads == 0)
        #expect(contacts.isSyncing == false)
    }

    // MARK: Cards

    @Test func aCardKeepsItsAddressesInOrderTrimmedAndAtMostTen() throws {
        let addresses = [" ", "first@example.com "] + (2...12).map { "a\($0)@example.com" }
        let card = try #require(SystemContact.card(
            identifier: "1", name: "Ben Ode", given: "Ben", family: "Ode", nickname: "", organization: "",
            emails: addresses.map { ContactEmail(address: $0, label: "Home") }, thumbnail: nil, myAddresses: []
        ))

        #expect(card.emails.count == SystemContact.mostAddresses)
        #expect(card.emails.first == ContactEmail(address: "first@example.com", label: "Home"))
        #expect(card.isMe == false)
    }

    @Test func aCardWithoutAnAddressIsLeftOut() {
        let card = SystemContact.card(
            identifier: "1", name: "Ben Ode", given: "Ben", family: "Ode", nickname: "", organization: "",
            emails: [ContactEmail(address: "  ", label: "Home")], thumbnail: nil, myAddresses: []
        )
        #expect(card == nil)
    }

    @Test(arguments: [
        ("ana@example.com", true),
        ("  Ana@Example.COM\n", true),
        ("ana@example.org", false),
        ("ana.example.com", false),
    ])
    func theUsersOwnCardHasOneOfTheirAddresses(address: String, isMe: Bool) throws {
        let card = try #require(SystemContact.card(
            identifier: "1", name: "Ana", given: "Ana", family: "", nickname: "", organization: "",
            emails: [ContactEmail(address: address, label: "")], thumbnail: nil,
            myAddresses: Set(["ana@example.com"].map(SystemContact.normalized))
        ))
        #expect(card.isMe == isMe)
    }

    @Test func theDemoHasItsOwnCardsAndTheUsersCard() {
        let cards = SampleData.systemContacts(myAddresses: [SampleData.work.email])
        #expect(cards.filter(\.isMe).map(\.identifier) == ["sample-card-luan"])
        #expect(cards.count(where: { $0.thumbnail != nil }) == 2)
        for thumbnail in cards.compactMap(\.thumbnail) {
            #expect(ContactThumbnail.prepared(thumbnail) == thumbnail)
        }
    }
}
