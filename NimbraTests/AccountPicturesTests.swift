import Foundation
import NimbraCore
import Testing
import UIKit
@testable import Nimbra

/// Account pictures (chosen, removed, the provider's) and the user's own mail wearing them:
/// own copies always, received mail only on `pass`. No network.
@MainActor
struct AccountPicturesTests {
    private static let photo = SamplePicture(color: 0x336699, mark: .person).png(pixels: 96)!

    private func app(_ engine: FakeEngine) async -> AppModel {
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    private func show(_ key: SenderPictureKey, in app: AppModel) -> SenderPictureSlot {
        let slot = SenderPictureSlot()
        app.pictures.show(key, in: slot)
        return slot
    }

    // MARK: The user's own mail

    @Test func ownMailWearsTheAccountPictureOnlyWhereItMay() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.keptPhotos["g1"] = Self.photo }
        let app = await app(engine)
        let sent = show(SenderPictureKey(address: "ana@gmail.com", authenticity: .unknown, pixels: 64, ownCopy: true), in: app)
        let toSelf = show(SenderPictureKey(address: "ANA@gmail.com", authenticity: .pass, pixels: 64), in: app)
        let forged = show(SenderPictureKey(address: "ana@gmail.com", authenticity: .fail, pixels: 32), in: app)
        let unchecked = show(SenderPictureKey(address: "ana@gmail.com", authenticity: .unknown, pixels: 128), in: app)
        await app.pictures.settled()

        #expect(sent.image != nil)
        #expect(toSelf.image != nil)
        // A "From: me" that did not pass never wears the user's picture.
        #expect(forged.image == nil)
        #expect(unchecked.image == nil)
    }

    @Test func choosingAPictureShowsItOnTheUsersOwnMail() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        let sent = show(SenderPictureKey(address: "ana@gmail.com", authenticity: .unknown, pixels: 64, ownCopy: true), in: app)
        await app.pictures.settled()
        #expect(sent.image == nil)

        await app.chooseAccountPicture("g1", data: Self.photo)
        await app.pictures.settled()
        #expect(sent.image != nil)
        #expect(app.accountPhotos["g1"] != nil)
        #expect(app.chosenPictures == ["g1"])
    }

    // MARK: Choosing and removing

    @Test func aChosenPictureIsMadeSmallAndRemovingItBringsBackTheProvidersPhoto() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.keptPhotos["g1"] = Self.photo
            $0.photos["g1"] = .image(bytes: Self.photo)
        }
        let app = await app(engine)
        await app.loadAccountPhotos()
        #expect(app.chosenPictures.isEmpty)

        // A large photo goes to the engine as a JPEG of at most 1024 px and 1 MB.
        let large = try #require(SamplePicture(color: 0x993366, mark: .square).png(pixels: 1024))
        let huge = try #require(UIGraphicsImageRenderer(size: CGSize(width: 3000, height: 2000), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return format
        }()).pngData { _ in UIImage(data: large)?.draw(in: CGRect(x: 0, y: 0, width: 3000, height: 2000)) })
        await app.chooseAccountPicture("g1", data: huge)
        let kept = try #require(engine.state.withLock { $0.chosenPictures["g1"] })
        #expect(kept.count <= AccountPicture.maxBytes)
        let image = try #require(UIImage(data: kept))
        #expect(max(image.size.width, image.size.height) == 1024)
        #expect(app.chosenPictures == ["g1"])

        await app.removeAccountPicture("g1")
        #expect(engine.state.withLock { $0.chosenPictures["g1"] } == nil)
        #expect(app.chosenPictures.isEmpty)
        // The provider's photo shows again.
        #expect(app.accountPhotos["g1"] != nil)
    }

    @Test func aFileThatIsNoPictureSaysSoAndKeepsNothing() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = await app(engine)
        await app.chooseAccountPicture("g1", data: Data("not a picture".utf8))
        #expect(app.alert == .invalid("Nimbra could not read that file. Choose another picture."))
        #expect(!engine.calls.contains { $0.hasPrefix("setAccountPicture") })
        #expect(app.chosenPictures.isEmpty)
    }

    @Test func aChosenPictureStaysWhenTheProviderHasNone() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.chosenPictures["g1"] = Self.photo
            $0.photos["g1"] = .noPhoto
        }
        let app = await app(engine)
        await app.loadAccountPhotos()
        #expect(app.accountPhotos["g1"] != nil)
        #expect(app.chosenPictures == ["g1"])
    }

    @Test func anOlderMicrosoftSignInAsksToSignInAgain() async {
        let microsoft = NimbraCore.Account(id: "m1", email: "ana@contoso.com", kind: .microsoft, isDefault: true, aliases: [])
        let engine = FakeEngine(accounts: [microsoft])
        engine.state.withLock { $0.photos["m1"] = .notAllowed }
        let app = await app(engine)
        await app.loadAccountPhotos()
        #expect(app.photosNotAllowed == ["m1"])

        // Signed in again: the photo comes.
        engine.state.withLock { $0.photos["m1"] = .image(bytes: Self.photo) }
        await app.askAccountPhoto("m1")
        #expect(app.photosNotAllowed.isEmpty)
        #expect(app.accountPhotos["m1"] != nil)
    }

    // MARK: Messages

    @Test func aMessageKeepsWhetherItIsTheAccountsOwnCopy() {
        let message = Message(MailMessage(
            key: "", from: NimbraCore.Person(name: "Ana", address: "ana@gmail.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana", address: "ana@gmail.com", others: [], messageId: "m", timestampMs: 0,
            snippet: "", blocks: [], text: "", html: nil, attachments: [], unsubscribe: nil, authenticity: .unknown, ownCopy: true
        ))
        #expect(message.ownCopy)
    }
}
