import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Always load images from a sender or a domain: the engine's rule decides per message, only
/// mail that passed DMARC loads by itself, and the list is kept in Preferences.
@MainActor
struct ImagesFromTests {
    private static let sender = Person(name: "Mira", email: "Mira@News.Example.com")
    private static let thread = Nimbra.MailThread.ID(account: "g1", thread: "t1")
    private static let smime = SecurityFixture.security(nil, .decrypted, scheme: .smime)

    private static func message(
        _ id: String = "m", authenticity: Authenticity = .pass, ownCopy: Bool = false,
        bin: MessageBin? = nil, security: MessageSecurity? = nil
    ) -> Message {
        var message = Message(
            id: id, from: sender, to: [], date: .now, body: "", html: "<img src=https://a/x>",
            authenticity: authenticity, ownCopy: ownCopy
        )
        message.bin = bin
        message.security = security
        return message
    }

    /// Opens a conversation of `messages`, listed in `mailbox` (nil: in no list, as from a
    /// search), with Load remote images on.
    private func open(_ messages: [Message], in mailbox: Mailbox?, _ app: AppModel) {
        app.readingOptions.loadImages = true
        var thread = Nimbra.MailThread(row: Fixture.row("t1"), account: "g1")
        app.listings = mailbox.map { [ListingKey(account: "g1", mailbox: $0): Listing(threads: [thread])] } ?? [:]
        thread.arrange(messages, in: app.bin(openedIn: Self.thread))
        app.opened[Self.thread] = thread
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
        #expect(app.loadsImages(Self.message("pass"), in: Self.thread))
        #expect(!app.loadsImages(Self.message("fail", authenticity: .fail), in: Self.thread))
        #expect(!app.loadsImages(Self.message("unknown", authenticity: .unknown), in: Self.thread))
    }

    @Test func anUnlistedSenderStillAsks() async {
        let app = await app(imagesFrom: ["someone@else.example"])
        #expect(!app.loadsImages(Self.message(), in: Self.thread))
    }

    @Test func theReaderAndTheUsersOwnCopiesIgnoreTheList() async {
        let app = await app(imagesFrom: ["example.com"])
        // Your own Sent or Drafts follow the plain setting, here off.
        #expect(!app.loadsImages(Self.message("own", ownCopy: true), in: Self.thread))
        app.readingOptions.loadImages = true
        #expect(app.loadsImages(Self.message("own", ownCopy: true), in: Self.thread))
        app.readingOptions.loadImages = false
        // The reader asks every time.
        let read = Self.message("reader")
        app.switchView(read)
        #expect(!app.loadsImages(read, in: Self.thread))
    }

    @Test func alwaysFromOffersTheAddressAndTheDomainForPassedMailOnly() async {
        let app = await app()
        let choices = app.alwaysLoadChoices(Self.message(), in: Self.thread)
        #expect(choices == [
            ImagesSource(entry: "mira@news.example.com", wholeDomain: false),
            ImagesSource(entry: "news.example.com", wholeDomain: true),
        ])
        #expect(app.alwaysLoadChoices(Self.message(authenticity: .fail), in: Self.thread).isEmpty)
        #expect(app.alwaysLoadChoices(Self.message(authenticity: .unknown), in: Self.thread).isEmpty)
        #expect(app.alwaysLoadChoices(Self.message(ownCopy: true), in: Self.thread).isEmpty)
    }

    @Test func aPersonalProvidersDomainIsNotOffered() async {
        let app = await app()
        let gmail = Message(
            id: "g", from: Person(name: "Ana", email: "Ana@Gmail.com"), to: [], date: .now, body: "",
            html: "<img src=https://a/x>", authenticity: .pass
        )
        #expect(app.alwaysLoadChoices(gmail, in: Self.thread) == [ImagesSource(entry: "ana@gmail.com", wholeDomain: false)])
    }

    @Test func aListedSenderIsNotOfferedAgain() async {
        let app = await app(imagesFrom: ["example.com"])
        #expect(app.alwaysLoadChoices(Self.message(), in: Self.thread).isEmpty)
    }

    @Test func alwaysFromKeepsTheEntryAndLoadsAtOnce() async {
        let engine = FakeEngine()
        let app = await app(engine, imagesFrom: ["old@example.org"])
        let message = Self.message()
        let domain = ImagesSource(entry: "news.example.com", wholeDomain: true)

        await app.alwaysLoadImages(domain, for: message, in: Self.thread)

        let kept = engine.state.withLock { $0.preferences }
        #expect(kept.imagesFrom == ["old@example.org", "news.example.com"])
        // Nothing else changed.
        #expect(!kept.loadImages)
        #expect(app.preferences == kept)
        #expect(app.readingOptions.imagesFrom == kept.imagesFrom)
        #expect(app.loadsImages(message, in: Self.thread))
        // Another message from them loads by itself.
        #expect(app.loadsImages(Self.message("next"), in: Self.thread))

        // Chosen again, it is not added twice.
        await app.alwaysLoadImages(domain, for: Self.message("next"), in: Self.thread)
        #expect(engine.state.withLock { $0.preferences.imagesFrom } == ["old@example.org", "news.example.com"])
    }

    @Test func alwaysFromIsRefusedForMailThatDidNotPass() async {
        let engine = FakeEngine()
        let app = await app(engine)
        let forged = Self.message(authenticity: .fail)
        await app.alwaysLoadImages(ImagesSource(entry: "news.example.com", wholeDomain: true), for: forged, in: Self.thread)
        #expect(engine.state.withLock { $0.preferences.imagesFrom }.isEmpty)
        #expect(!app.loadsImages(forged, in: Self.thread))
    }

    @Test func removingAnEntryKeepsTheOthers() async {
        let engine = FakeEngine()
        let app = await app(engine, imagesFrom: ["a@example.org", "example.com", "b.example"])

        await app.removeImagesFrom(["example.com"])

        #expect(engine.state.withLock { $0.preferences.imagesFrom } == ["a@example.org", "b.example"])
        #expect(app.preferences.imagesFrom == ["a@example.org", "b.example"])
        #expect(!app.loadsImages(Self.message(), in: Self.thread))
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

    // MARK: Spam and Trash

    @Test func imagesWaitInSpamAndTrashWhereverTheyAreOpen() async {
        let app = await app()
        let kept = Self.message()
        open([kept], in: .inbox, app)
        #expect(app.loadsImages(kept, in: Self.thread))
        for (bin, mailbox) in [(MessageBin.spam, Mailbox.spam), (.trash, .trash)] {
            let binned = Self.message(bin: bin)
            // From its list, and from a search.
            for place in [mailbox, nil] {
                open([binned], in: place, app)
                #expect(!app.loadsImages(binned, in: Self.thread))
                #expect(app.alwaysLoadChoices(binned, in: Self.thread).isEmpty)
            }
            // One that does not say where it is: its list does.
            open([kept], in: mailbox, app)
            #expect(!app.loadsImages(kept, in: Self.thread))
        }
    }

    @Test func aSharedMailboxsSpamAndTrashWaitToo() async {
        let app = await app()
        app.sharedFolders["g1"] = SharedFolder.all(in: [
            NimbraCore.Label(id: "s-inbox", name: "Inbox", shared: SharedPlace(group: "g", name: "support@example.com", role: .inbox)),
            NimbraCore.Label(id: "s-spam", name: "Junk", shared: SharedPlace(group: "g", name: "support@example.com", role: .spam)),
        ])
        let message = Self.message()
        open([message], in: .label(id: "s-inbox"), app)
        #expect(app.loadsImages(message, in: Self.thread))
        open([message], in: .label(id: "s-spam"), app)
        #expect(!app.loadsImages(message, in: Self.thread))
    }

    @Test func aPartlyDeletedConversationLoadsInTheInbox() async {
        let app = await app()
        let deleted = Self.message("old", bin: .trash)
        let reply = Self.message("reply")
        open([deleted, reply], in: .inbox, app)
        #expect(app.loadsImages(reply, in: Self.thread))
        // The deleted one, shown on asking, waits.
        #expect(!app.loadsImages(deleted, in: Self.thread))
        // With one in Spam, all of it waits.
        open([Self.message("old", bin: .spam), reply], in: .inbox, app)
        #expect(!app.loadsImages(reply, in: Self.thread))
    }

    @Test func aListedSenderWaitsInSpamAndLoadImagesStillLoads() async {
        let app = await app(imagesFrom: ["example.com"])
        let spam = Self.message("spam", bin: .spam)
        let other = Self.message("other", bin: .spam)
        open([spam, other], in: .spam, app)
        #expect(!app.loadsImages(spam, in: Self.thread))
        // Load images: that message's alone.
        app.imagesAllowed.insert(spam.id)
        #expect(app.loadsImages(spam, in: Self.thread))
        #expect(!app.loadsImages(other, in: Self.thread))
    }

    @Test func alwaysFromIsRefusedInSpam() async {
        let engine = FakeEngine()
        let app = await app(engine)
        let spam = Self.message(bin: .spam)
        open([spam], in: .spam, app)
        await app.alwaysLoadImages(ImagesSource(entry: "news.example.com", wholeDomain: true), for: spam, in: Self.thread)
        #expect(engine.state.withLock { $0.preferences.imagesFrom }.isEmpty)
        #expect(!app.loadsImages(spam, in: Self.thread))
    }

    // MARK: Decrypted with S/MIME

    @Test func imagesWaitInAConversationDecryptedWithSmime() async {
        let app = await app()
        let sealed = Self.message("sealed", security: Self.smime)
        let plain = Self.message("plain")
        let own = Self.message("own", ownCopy: true, security: Self.smime)
        open([sealed, plain, own], in: .inbox, app)
        for message in [sealed, plain, own] {
            #expect(!app.loadsImages(message, in: Self.thread))
        }
        #expect(!app.alwaysLoadChoices(sealed, in: Self.thread).isEmpty)
        app.imagesAllowed.insert(sealed.id)
        #expect(app.loadsImages(sealed, in: Self.thread))
        // OpenPGP refuses mail that was changed, and a signature alone hides nothing.
        for security in [SecurityFixture.security(nil, .decrypted), SecurityFixture.security(.trusted, scheme: .smime)] {
            let message = Self.message("other", security: security)
            open([message], in: .inbox, app)
            #expect(app.loadsImages(message, in: Self.thread))
        }
    }

    @Test func aListedSendersSmimeMailLoadsOnlyWhenItPassedDmarc() async {
        // By address, which ordinary mail nothing could be told of is let in by.
        let app = await app(imagesFrom: ["mira@news.example.com"])
        for (authenticity, loads) in [(Authenticity.pass, true), (.unknown, false), (.fail, false)] {
            let sealed = Self.message(authenticity: authenticity, security: Self.smime)
            open([sealed], in: .inbox, app)
            #expect(app.loadsImages(sealed, in: Self.thread) == loads)
        }
        // Never in Spam.
        let spam = Self.message(bin: .spam, security: Self.smime)
        open([spam], in: .spam, app)
        #expect(!app.loadsImages(spam, in: Self.thread))
    }
}
