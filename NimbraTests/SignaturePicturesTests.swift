import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A picture in a signature: laid out, taken apart again to edit, shown, and always saved by
/// its address.
@MainActor
struct SignaturePicturesTests {
    private let kept = KeptSignaturePicture(
        id: String(repeating: "a", count: 64), src: "nimbra-sig:" + String(repeating: "a", count: 64), width: 200, height: 100
    )
    private let text = "<div>Ana <b>Lima</b></div>"

    private func parts(_ html: String) -> SignatureParts? {
        SignaturePictures.parts(html) { _ in (200, 100) }
    }

    @Test func aSignatureOpensAsItWasLaidOut() {
        for placement in [SignaturePicturePlacement.beside, .above] {
            for size in [SignaturePictureSize.small, .medium, .large] {
                let picture = SignaturePicture(kept: kept, alt: "Ana & \"Co\"", placement: placement, size: size)
                let html = SignaturePictures.html(text, picture)
                #expect(html.contains(kept.src))
                #expect(parts(html) == SignatureParts(text: text, picture: picture), "\(placement) \(size)")
            }
        }
    }

    @Test func anEmptyEditorIsNoText() throws {
        let html = SignaturePictures.html("<div><br></div>", SignaturePicture(kept: kept))
        let found = try #require(parts(html))
        #expect(found.text.isEmpty)
        #expect(found.picture?.placement == .above)
    }

    @Test func aSizeOfItsOwnStaysUntilAnotherIsChosen() throws {
        let html = SignaturePictures.html("<div>Ana</div>", SignaturePicture(kept: kept))
            .replacingOccurrences(of: "width=\"128\" height=\"64\"", with: "width=\"150\" height=\"75\"")
        #expect(html.contains("height=\"75\""))
        let found = try #require(parts(html))
        var picture = try #require(found.picture)
        #expect(picture.size == nil)
        #expect(SignaturePictures.html(found.text, picture) == html)
        picture.size = .large
        picture.own = nil
        #expect(SignaturePictures.html(found.text, picture).contains("height=\"96\""))
    }

    @Test func anyOtherLayoutIsEditedAsHTML() {
        let image = "<img src=\"\(kept.src)\" width=\"128\" height=\"64\" style=\"vertical-align:middle\">"
        let others = [
            // In the middle of the text, twice, over a list, from the web.
            "<div>Ana</div><div>\(image)</div>",
            "<div>\(image)</div><div>\(image)</div>",
            "<div>\(image)</div><ul><li>Ana</li></ul>",
            "<div><img src=\"https://e.test/l.png\" style=\"vertical-align:middle\"></div>Ana",
            // Its size is left to the picture: taking it apart would lose that.
            "<div><img src=\"\(kept.src)\" style=\"vertical-align:middle\"></div>Ana",
        ]
        for html in others { #expect(parts(html) == nil, "\(html)") }
        // No longer kept.
        #expect(SignaturePictures.parts("<div>\(image)</div>Ana") { _ in nil } == nil)
    }

    @Test func aPictureIsSavedByItsAddressAndShownItself() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        guard case .kept(let added) = await app.addSignaturePicture(Data([1, 2, 3])) else {
            Issue.record("The picture was refused")
            return
        }
        let html = SignaturePictures.html("<div>Ana</div>", SignaturePicture(kept: added))
        #expect(await app.saveSignature(nil, account: "g1", name: "Work", html: html, isDefault: true))
        let saved = try #require(app.signatures["g1"]?.first).html
        #expect(saved.contains(added.src))
        #expect(!saved.contains("data:"))
        let shown = await app.signatureShown(saved)
        #expect(shown.contains("src=\"data:image/png;base64,AQID\""))
        #expect(!shown.contains(SignaturePictures.scheme))
        let parts = await app.signatureParts(saved) { _ in (300, 96) }
        #expect(parts.text == "<div>Ana</div>")
        #expect(parts.picture?.kept == added)
        #expect(await app.signaturePictureBytes(added.src) == Data([1, 2, 3]))
    }

    @Test func aRefusedPictureSaysWhyInTheUsersLanguage() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        #expect(await app.addSignaturePicture(nil) == .refused(SignaturePictures.unreadable))
        let large = Data(count: SignaturePictures.limit + 1)
        #expect(await app.addSignaturePicture(large) == .refused(SignaturePictures.tooLarge))
        // The engine's own words (core's `PictureError`).
        let refusals = [
            ("the file is not a PNG, JPEG, GIF or WebP picture", String(localized: "Nimbra can’t use that file. Choose a PNG, JPEG, GIF or WebP picture.")),
            ("the picture is too detailed to send in a signature", String(localized: "That picture is too detailed for a signature. A simpler logo works best.")),
            ("the picture is larger than 10 MB", SignaturePictures.tooLarge),
        ]
        for (words, said) in refusals {
            engine.fail("addSignaturePicture", with: .Invalid(message: words))
            #expect(await app.addSignaturePicture(Data([1])) == .refused(said))
        }
        engine.fail("addSignaturePicture", with: .Failed(message: "the picture could not be saved"))
        #expect(await app.addSignaturePicture(Data([1])) == .refused(SignaturePictures.notSaved))
        #expect(app.alert == nil)
    }

    @Test func aDescriptionIsOneLineOfAtMostWhatTheEngineKeeps() {
        #expect(SignaturePictures.alt("Two\nlines") == "Two lines")
        #expect(SignaturePictures.alt(String(repeating: "a", count: 300)).count == SignaturePictures.altLimit)
    }
}
