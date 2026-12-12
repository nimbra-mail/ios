import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Always load images from a sender or a domain: the engine's rule decides per message, only
/// mail that passed DMARC loads by itself, and the list is kept in Preferences.
@MainActor
struct ImagesFromTests {
    private static let sender = Person(name: "Mira", email: "Mira@News.Example.com")

    private static func message(
        _ id: String = "m", authenticity: Authenticity = .pass, ownCopy: Bool = false
    ) -> Message {
        Message(
            id: id, from: sender, to: [], date: .now, body: "", html: "<img src=https://a/x>",
            authenticity: authenticity, ownCopy: ownCopy
        )
    }

    /// An app with Load remote images off, its preferences read from the engine.
    private func app(_ engine: FakeEngine = FakeEngine(), imagesFrom: [String] = []) async -> AppModel {
        engine.state.withLock {
            $0.preferences.loadImages = false
            $0.preferences.imagesFrom = imagesFrom
        }
        let app = Fixture.app(engine)
        await app.loadReadingOptions()
        await app.loadPreferences()
        return app
    }

    @Test func aListedSenderLoadsOnlyWhenTheirMailPassedDmarc() async {
        let app = await app(imagesFrom: ["example.com"])
        #expect(app.loadsImages(Self.message("pass")))
        #expect(!app.loadsImages(Self.message("fail", authenticity: .fail)))
        #expect(!app.loadsImages(Self.message("unknown", authenticity: .unknown)))
    }

    @Test func anUnlistedSenderStillAsks() async {
        let app = await app(imagesFrom: ["someone@else.example"])
        #expect(!app.loadsImages(Self.message()))
    }

    @Test func theReaderAndTheUsersOwnCopiesIgnoreTheList() async {
        let app = await app(imagesFrom: ["example.com"])
        // Your own Sent or Drafts follow the plain setting, here off.
        #expect(!app.loadsImages(Self.message("own", ownCopy: true)))
        app.readingOptions.loadImages = true
        #expect(app.loadsImages(Self.message("own", ownCopy: true)))
        app.readingOptions.loadImages = false
        // The reader asks every time.
        let read = Self.message("reader")
        app.switchView(read)
        #expect(!app.loadsImages(read))
    }

    @Test func alwaysFromOffersTheAddressAndTheDomainForPassedMailOnly() async {
        let app = await app()
        let choices = app.alwaysLoadChoices(Self.message())
        #expect(choices == [
            ImagesSource(entry: "mira@news.example.com", wholeDomain: false),
            ImagesSource(entry: "news.example.com", wholeDomain: true),
        ])
        #expect(app.alwaysLoadChoices(Self.message(authenticity: .fail)).isEmpty)
        #expect(app.alwaysLoadChoices(Self.message(authenticity: .unknown)).isEmpty)
        #expect(app.alwaysLoadChoices(Self.message(ownCopy: true)).isEmpty)
    }

    @Test func aPersonalProvidersDomainIsNotOffered() async {
        let app = await app()
        let gmail = Message(
            id: "g", from: Person(name: "Ana", email: "Ana@Gmail.com"), to: [], date: .now, body: "",
            html: "<img src=https://a/x>", authenticity: .pass
        )
        #expect(app.alwaysLoadChoices(gmail) == [ImagesSource(entry: "ana@gmail.com", wholeDomain: false)])
    }

    @Test func aListedSenderIsNotOfferedAgain() async {
        let app = await app(imagesFrom: ["example.com"])
        #expect(app.alwaysLoadChoices(Self.message()).isEmpty)
    }

    @Test func alwaysFromKeepsTheEntryAndLoadsAtOnce() async {
        let engine = FakeEngine()
        let app = await app(engine, imagesFrom: ["old@example.org"])
        let message = Self.message()
        let domain = ImagesSource(entry: "news.example.com", wholeDomain: true)

        await app.alwaysLoadImages(domain, for: message)

        let kept = engine.state.withLock { $0.preferences }
        #expect(kept.imagesFrom == ["old@example.org", "news.example.com"])
        // Nothing else changed.
        #expect(!kept.loadImages)
        #expect(app.preferences == kept)
        #expect(app.readingOptions.imagesFrom == kept.imagesFrom)
        #expect(app.loadsImages(message))
        // Another message from them loads by itself.
        #expect(app.loadsImages(Self.message("next")))

        // Chosen again, it is not added twice.
        await app.alwaysLoadImages(domain, for: Self.message("next"))
        #expect(engine.state.withLock { $0.preferences.imagesFrom } == ["old@example.org", "news.example.com"])
    }

    @Test func alwaysFromIsRefusedForMailThatDidNotPass() async {
        let engine = FakeEngine()
        let app = await app(engine)
        let forged = Self.message(authenticity: .fail)
        await app.alwaysLoadImages(ImagesSource(entry: "news.example.com", wholeDomain: true), for: forged)
        #expect(engine.state.withLock { $0.preferences.imagesFrom }.isEmpty)
        #expect(!app.loadsImages(forged))
    }

    @Test func removingAnEntryKeepsTheOthers() async {
        let engine = FakeEngine()
        let app = await app(engine, imagesFrom: ["a@example.org", "example.com", "b.example"])

        await app.removeImagesFrom(["example.com"])

        #expect(engine.state.withLock { $0.preferences.imagesFrom } == ["a@example.org", "b.example"])
        #expect(app.preferences.imagesFrom == ["a@example.org", "b.example"])
        #expect(!app.loadsImages(Self.message()))
    }

    @Test func aRefusedChangeIsPutBack() async {
        let engine = FakeEngine()
        let app = await app(engine, imagesFrom: ["example.com"])
        engine.fail("setPreferences", with: .Failed(message: "Disk full"))
        await app.removeImagesFrom(["example.com"])
        #expect(app.preferences.imagesFrom == ["example.com"])
        #expect(app.readingOptions.imagesFrom == ["example.com"])
        #expect(app.alert != nil)
    }
}
