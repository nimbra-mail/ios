import Foundation
import NimbraCore
import Testing
@testable import Nimbra

@MainActor
struct SenderPicturesTests {
    private static let png = SamplePicture(color: 0x336699, mark: .dot).png(pixels: 64)!
    private static func picture(_ source: AvatarSourceId = .gravatar) -> SenderPicture {
        SenderPicture(bytes: png, kind: .png, source: source)
    }

    private static func key(_ address: String, _ authenticity: Authenticity = .unknown) -> SenderPictureKey {
        SenderPictureKey(address: address, authenticity: authenticity, pixels: 64)
    }

    /// Shows `key` as an avatar would, and returns the slot it draws from.
    private func show(_ key: SenderPictureKey, in app: AppModel) -> SenderPictureSlot {
        let slot = SenderPictureSlot()
        app.pictures.show(key, in: slot)
        return slot
    }

    private func app(_ engine: FakeEngine = FakeEngine(accounts: [Fixture.gmail])) async -> AppModel {
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    // MARK: Looking up

    @Test func keptPicturesComeFirstInOneReadAndOnlyTheRestAreAsked() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.keptPictures["kept@example.com"] = Self.picture()
            state.pictures["new@example.com"] = Self.picture()
        }
        let app = await app(engine)
        let kept = show(Self.key("kept@example.com"), in: app)
        let new = show(Self.key("new@example.com"), in: app)
        let nobody = show(Self.key("nobody@example.com"), in: app)
        await app.pictures.settled()

        #expect(kept.image != nil)
        #expect(new.image != nil)
        #expect(nobody.image == nil)
        #expect(engine.calls.filter { $0.hasPrefix("cachedSenderPictures") } == ["cachedSenderPictures 3"])
        let asked = engine.state.withLock { $0.pictureRequests.map(\.address) }
        #expect(Set(asked) == ["new@example.com", "nobody@example.com"])
    }

    @Test(.timeLimit(.minutes(1)))
    func atMostFourAreAskedAtOnceAndAvatarsThatWentAwayAreNot() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let gate = DispatchSemaphore(value: 0)
        let (started, starting) = AsyncStream.makeStream(of: String.self)
        engine.state.withLock { state in
            state.pictureGate = gate
            state.pictureStarted = starting
        }
        let app = await app(engine)
        let keys = (1...6).map { Self.key("person\($0)@example.com") }
        let slots = keys.map { show($0, in: app) }

        // The four asked first are held; the two still waiting go off screen.
        var first: Set<String> = []
        for await address in started {
            first.insert(address)
            if first.count == 4 { break }
        }
        for (key, slot) in zip(keys, slots) where !first.contains(key.address) {
            app.pictures.hide(key, in: slot)
        }
        for _ in 0..<4 { gate.signal() }
        await app.pictures.settled()

        let asked = engine.state.withLock { $0.pictureRequests.map(\.address) }
        #expect(asked.count == 4)
        #expect(Set(asked) == first)
        #expect(engine.state.withLock { $0.mostPicturesAsking } == 4)
    }

    @Test func theMailsAuthenticityIsAskedWithAsItIsAndAFailedOneNeverSharesAPicture() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.pictures["boss@example.com"] = Self.picture(.business) }
        let app = await app(engine)
        let genuine = MailThread(row: Fixture.row("t1", from: "Boss@Example.com", authenticity: .pass), account: "g1")
        let forged = MailThread(row: Fixture.row("t2", from: "boss@example.com", authenticity: .fail), account: "g1")
        let genuineSender = try #require(genuine.sender)
        let forgedSender = try #require(forged.sender)
        let genuineKey = try #require(SenderPictureKey(person: genuineSender, authenticity: genuine.authenticity, points: 40, scale: 3))
        let forgedKey = try #require(SenderPictureKey(person: forgedSender, authenticity: forged.authenticity, points: 40, scale: 3))

        let genuineSlot = show(genuineKey, in: app)
        await app.pictures.settled()
        let forgedSlot = show(forgedKey, in: app)
        await app.pictures.settled()

        let asked = engine.state.withLock { $0.pictureRequests }
        #expect(asked.map(\.authenticity) == [.pass, .fail])
        #expect(asked.allSatisfy { $0.address == "boss@example.com" && $0.pixels == 128 })
        #expect(genuineSlot.image != nil)
        #expect(forgedSlot.image == nil)
    }

    @Test func eachParticipantIsJudgedByTheirOwnLatestMessage() {
        let ana = Person(name: "Ana", email: "ana@example.com")
        let ben = Person(name: "Ben", email: "ben@example.com")
        let cleo = Person(name: "Cleo", email: "cleo@example.com")
        let thread = MailThread(id: .init(account: "g1", thread: "t1"), subject: "Plans", messages: [
            Message(from: ana, to: [ben], date: .distantPast, body: "Hi", authenticity: .fail),
            Message(from: ben, to: [ana, cleo], date: .distantPast, body: "Hi", authenticity: .fail),
            Message(from: Person(name: "Ana", email: "ANA@example.com"), to: [ben], date: .distantPast, body: "Hi", authenticity: .pass),
        ])
        #expect(thread.senderAuthenticity(of: ana) == .pass)
        #expect(thread.senderAuthenticity(of: ben) == .fail)
        #expect(thread.senderAuthenticity(of: cleo) == .unknown)
        #expect(thread.authenticity == .pass)
    }

    @Test func aMissingPictureWaitsADayAndAFailureIsAskedAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        var now = Date(milliseconds: 1_800_000_000_000)
        app.pictures.now = { now }
        let missing = Self.key("missing@example.com")
        let failing = Self.key("failing@example.com")
        let missingSlot = SenderPictureSlot()
        let failingSlot = SenderPictureSlot()

        app.pictures.show(missing, in: missingSlot)
        await app.pictures.settled()
        engine.fail("senderPicture", with: .Offline)
        app.pictures.show(failing, in: failingSlot)
        await app.pictures.settled()
        #expect(!app.isOffline)

        for (key, slot) in [(missing, missingSlot), (failing, failingSlot)] {
            app.pictures.hide(key, in: slot)
            app.pictures.show(key, in: slot)
        }
        await app.pictures.settled()
        let asked = { (key: SenderPictureKey) in engine.calls.filter { $0 == "senderPicture \(key.address)" }.count }
        #expect(asked(missing) == 1)
        #expect(asked(failing) == 2)

        now += SenderPictures.missingFor
        app.pictures.hide(missing, in: missingSlot)
        app.pictures.show(missing, in: missingSlot)
        await app.pictures.settled()
        #expect(asked(missing) == 2)
    }

    @Test func aPictureThatCouldNotBeAskedIsAskedAgainOnRetry() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.pictures["ana@example.com"] = Self.picture() }
        let app = await app(engine)
        engine.fail("senderPicture", with: .Offline)
        let ana = show(Self.key("ana@example.com"), in: app)
        await app.pictures.settled()
        let gone = Self.key("gone@example.com")
        engine.fail("senderPicture", with: .Offline)
        let goneSlot = show(gone, in: app)
        await app.pictures.settled()
        app.pictures.hide(gone, in: goneSlot)
        #expect(ana.image == nil)

        app.pictures.retry()
        await app.pictures.settled()
        #expect(ana.image != nil)
        #expect(engine.calls.filter { $0 == "senderPicture gone@example.com" }.count == 1)
    }

    @Test(arguments: [
        (CGFloat(40), CGFloat(3), UInt32(128)), (20, 2, 64), (16, 1, 32), (10, 3, 32),
        (64, 3, 256), (100, 3, 512), (200, 3, 512), (24, 0, 32),
    ])
    func sizesSnapToTheKeptOnes(points: CGFloat, scale: CGFloat, pixels: UInt32) {
        #expect(SenderPictureKey.pixels(points: points, scale: scale) == pixels)
    }

    @Test func someoneWithoutAnAddressAsksForNothing() {
        #expect(SenderPictureKey(person: Person(name: "Draft", email: ""), authenticity: .pass, points: 40, scale: 3) == nil)
        let key = SenderPictureKey(person: Person(name: "Ana", email: " Ana@Example.com "), authenticity: .pass, points: 40, scale: 3)
        #expect(key?.address == "ana@example.com")
    }

    // MARK: Sources

    @Test func aMoveIsKeptAndARefusedOneGoesBack() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        await app.loadAvatarSources()

        // Apple Contacts is off: not listed, and it keeps its place through a move.
        #expect(app.shownAvatarSources.map(\.id) == [.business, .gravatar, .website, .google])
        await app.moveAvatarSources(from: [2], to: 0)
        #expect(app.shownAvatarSources.map(\.id) == [.website, .business, .gravatar, .google])
        #expect(app.avatarSources.map(\.id) == [.apple, .website, .business, .gravatar, .google])
        #expect(engine.avatarSources().map(\.id) == [.apple, .website, .business, .gravatar, .google])

        engine.fail("setAvatarSources", with: .Failed(message: "Disk full"))
        await app.moveAvatarSources(from: [0], to: 3)
        #expect(app.avatarSources.map(\.id) == [.apple, .website, .business, .gravatar, .google])
        #expect(app.alert == .failed("Disk full"))

        await app.moveAvatarSources(from: [1], to: 1)
        #expect(engine.calls.filter { $0 == "setAvatarSources" }.count == 2)
    }

    @Test func aSwitchIsKeptAndARefusedOneGoesBack() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        await app.loadAvatarSources()

        await app.setAvatarSource(.website, enabled: true)
        #expect(engine.avatarSources().first { $0.id == .website }?.enabled == true)

        engine.fail("setAvatarSources", with: .Failed(message: "Disk full"))
        await app.setAvatarSource(.gravatar, enabled: true)
        #expect(app.avatarSources.first { $0.id == .gravatar }?.enabled == false)
        #expect(app.alert == .failed("Disk full"))
    }

    @Test func everySourceCanBeOffAndPicturesOnScreenAreLookedUpAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.pictures["ana@example.com"] = Self.picture() }
        let app = await app(engine)
        await app.loadAvatarSources()
        let ana = show(Self.key("ana@example.com"), in: app)
        await app.pictures.settled()
        #expect(ana.image != nil)

        // The engine finds nothing once the sources are off.
        engine.state.withLock { $0.pictures = [:] }
        for source in app.avatarSources {
            await app.setAvatarSource(source.id, enabled: false)
        }
        await app.pictures.settled()
        #expect(app.avatarSources.allSatisfy { !$0.enabled })
        #expect(engine.avatarSources().allSatisfy { !$0.enabled })
        #expect(ana.image == nil)
        #expect(engine.state.withLock { $0.pictureRequests.count } > 1)
    }

    @Test func aPictureStaysWhileItsSourceIsOnAndGoesAtOnceWhenItIsTurnedOff() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.keptPictures["ana@example.com"] = Self.picture(.gravatar) }
        let app = await app(engine)
        await app.loadAvatarSources()
        // Gravatar is off until the user turns it on.
        await app.setAvatarSource(.gravatar, enabled: true)
        let ana = show(Self.key("ana@example.com"), in: app)
        await app.pictures.settled()
        #expect(ana.image != nil)

        // Website icons are on now and cannot be asked: Gravatar's picture stays.
        engine.state.withLock { $0.keptPictures = [:] }
        engine.fail("senderPicture", with: .Offline)
        await app.setAvatarSource(.website, enabled: true)
        await app.pictures.settled()
        #expect(ana.image != nil)

        await app.setAvatarSource(.gravatar, enabled: false)
        #expect(ana.image == nil)
    }

    // MARK: Privacy

    @Test func clearingKeptMailForgetsThePictures() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.keptPictures["ana@example.com"] = Self.picture() }
        let app = await app(engine)
        let ana = show(Self.key("ana@example.com"), in: app)
        await app.pictures.settled()
        #expect(ana.image != nil)

        await app.clearKeptMail()
        await app.pictures.settled()
        #expect(engine.calls.contains("clearAvatarCache"))
        #expect(ana.image == nil)
    }

    // MARK: Sample

    @Test func theSampleMailShowsSomePicturesAndSomeInitials() {
        let engine = SampleEngine()
        let requests = [SampleData.stripe, SampleData.mira, SampleData.ana].map {
            SenderPictureRequest(address: $0.email, authenticity: .pass, pixels: 64)
        }
        // The engine's defaults: logos only until Gravatar is turned on.
        #expect(engine.cachedSenderPictures(requests: requests).map { $0?.source } == [.business, nil, nil])
        try? engine.setAvatarSources(sources: engine.avatarSources().map { AvatarSource(id: $0.id, enabled: ![.website, .google].contains($0.id)) })
        #expect(engine.cachedSenderPictures(requests: requests).map { $0?.source } == [.business, .gravatar, nil])
        #expect(engine.cachedSenderPictures(requests: [SenderPictureRequest(address: SampleData.stripe.email, authenticity: .fail, pixels: 64)]) == [nil])
    }
}
