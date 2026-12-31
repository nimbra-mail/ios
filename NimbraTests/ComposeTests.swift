import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Writing: the HTML the engine builds and takes apart, addresses as chips, drafts that
/// save themselves, answers, drafts reopened and `mailto:` links. No network.
@MainActor
struct ComposeTests {
    // MARK: Layout

    @Test func addressRowsTakeTheirNaturalHeightWhenThereIsRoom() {
        let layout = ComposeWritingLayout(availableHeight: 600, naturalFieldsHeight: 138)
        #expect(layout.fieldsHeight == 138)
    }

    @Test func addressRowsScrollToLeaveTheMessageRoomWithTheKeyboardUp() {
        let layout = ComposeWritingLayout(availableHeight: 260, naturalFieldsHeight: 400)
        #expect(layout.fieldsHeight == 100)
        #expect(layout.availableHeight - layout.fieldsHeight == 160)
    }

    @Test func aShortScreenKeepsMostOfItsRoomForTheMessage() {
        let layout = ComposeWritingLayout(availableHeight: 160, naturalFieldsHeight: 400)
        #expect(layout.fieldsHeight == 56)
        #expect(ComposeWritingLayout(availableHeight: 0, naturalFieldsHeight: .infinity).fieldsHeight == 0)
    }

    // MARK: HTML

    @Test func ccAndBccMayBeHiddenOnlyWhileBothAreEmpty() {
        let composer = Composer(kind: .new, from: "g1")
        #expect(composer.ccAndBccAreEmpty)
        composer.typingBcc = "  "
        #expect(composer.ccAndBccAreEmpty)
        composer.typingCc = "ana@"
        #expect(!composer.ccAndBccAreEmpty)
        composer.typingCc = ""
        composer.add("ben@example.com", to: .bcc)
        #expect(!composer.ccAndBccAreEmpty)
    }

    @Test func aDraftsHtmlComesBackAsItWasWritten() {
        let written = "<div>Looks <b>great</b>, signing off.</div><div><ul><li>Slide 14</li></ul></div>"
        let signature = "<div>Luan Gjokaj</div><div>nimbra.me</div>"
        let html = messageHtml(written: written, signature: signature, quoted: "On Nov 26, Mira wrote:\n\nHi")
        let parts = splitDraftHtml(html: html)
        #expect(Composer.unwrapped(parts.written) == written)
        #expect(parts.signature == signature)

        let draft = DraftMessage(
            id: "d1", threadId: "", to: "mira@northwind.studio, Jonah <jonah@northwind.studio>", cc: "", bcc: "ana@northwind.studio",
            subject: "Re: Q4", body: "", quoted: "On Nov 26, Mira wrote:\n\nHi", html: html, attachments: [], reply: nil, from: nil
        )
        let composer = Composer(draft: draft, from: "g1")
        #expect(composer.written == written)
        #expect(composer.signature?.html == signature)
        #expect(composer.quoted == "On Nov 26, Mira wrote:\n\nHi")
        #expect(composer.to == ["mira@northwind.studio", "jonah@northwind.studio"])
        #expect(composer.bcc == ["ana@northwind.studio"])
        #expect(composer.showsCcBcc)
        #expect(composer.draftID == "d1")
    }

    @Test func savingAndReopeningAgainAndAgainChangesNothing() {
        var written = "<div>One</div><div><br></div><div>Two</div>"
        for _ in 0..<3 {
            let html = messageHtml(written: written, signature: "<div>S</div>", quoted: "On Mon, A wrote:\n\nHi")
            written = Composer.unwrapped(splitDraftHtml(html: html).written)
        }
        #expect(written == "<div>One</div><div><br></div><div>Two</div>")
        // Without a quote, too; and a wrapper that is not one element stays.
        let plain = messageHtml(written: "<div>A</div>", signature: nil, quoted: nil)
        #expect(Composer.unwrapped(splitDraftHtml(html: plain).written) == "<div>A</div>")
        #expect(Composer.unwrapped("<div dir=\"ltr\">A</div><div>B</div>") == "<div dir=\"ltr\">A</div><div>B</div>")
    }

    @Test func aPlainDraftOpensAsTheEditorsLines() {
        let draft = DraftMessage(
            id: "d2", threadId: "", to: "", cc: "", bcc: "", subject: "", body: "One\nTwo <3", quoted: nil, html: nil, attachments: [], reply: nil, from: nil
        )
        let composer = Composer(draft: draft, from: "g1")
        #expect(composer.written == textToHtml(text: "One\nTwo <3"))
        #expect(composer.written.contains("&lt;3"))
        #expect(composer.signature == nil)
    }

    @Test func theTextPartHasTheSignatureAfterDashesThenTheQuote() {
        let composer = Composer(kind: .reply, from: "g1")
        composer.text = "Thanks!\n"
        composer.signature = .init(id: "s1", html: "<div>Luan</div>")
        composer.signatureText = "Luan"
        composer.quoted = "On Nov 26, Mira wrote:\n\nHi"
        composer.to = ["mira@northwind.studio"]
        composer.typingTo = "ben@example.com"
        let message = composer.outgoing
        #expect(message.body == "Thanks!\n\n-- \nLuan\n\nOn Nov 26, Mira wrote:\n\nHi")
        #expect(message.to == "mira@northwind.studio, ben@example.com")
        #expect(message.html?.contains("Luan") == true)
    }

    // MARK: The cursor

    @Test(arguments: [Composer.Kind.reply, .replyAll])
    func anEmptyReplyStartsInTheMessage(_ kind: Composer.Kind) {
        let composer = Composer(kind: kind, from: "g1")
        // With no one to send it to, To comes first.
        #expect(!composer.startsInMessage)
        composer.to = ["mira@northwind.studio"]
        #expect(composer.startsInMessage)
        // Back from Undo send.
        composer.written = "<div>Thanks!</div>"
        #expect(!composer.startsInMessage)
    }

    @Test(arguments: [Composer.Kind.new, .forward, .draft])
    func theOthersDoNot(_ kind: Composer.Kind) {
        let composer = Composer(kind: kind, from: "g1")
        composer.to = ["mira@northwind.studio"]
        #expect(!composer.startsInMessage)
    }

    // MARK: Addresses

    @Test func aCommaOrSemicolonFinishesAnAddress() {
        var found = Recipients.chipify("mira@northwind.studio, jo", into: [], all: false)
        #expect(found.chips == ["mira@northwind.studio"])
        #expect(found.rest == "jo")

        found = Recipients.chipify("Jonah Reyes <jonah@northwind.studio>; MIRA@northwind.studio;", into: ["mira@northwind.studio"], all: false)
        #expect(found.chips == ["mira@northwind.studio", "jonah@northwind.studio"])
        #expect(found.rest.isEmpty)

        found = Recipients.chipify("not an address, ana@northwind.studio", into: [], all: true)
        #expect(found.chips == ["ana@northwind.studio"])
        #expect(found.rest == "not an address")
    }

    @Test func pickingASuggestionReplacesWhatWasTyped() {
        let composer = Composer(kind: .new, from: "g1")
        composer.typingTo = "jo"
        composer.add("jonah@northwind.studio", to: .to)
        composer.typingTo = "jon"
        composer.add("JONAH@northwind.studio", to: .to)
        #expect(composer.to == ["jonah@northwind.studio"])
        #expect(composer.typingTo.isEmpty)
    }

    @Test(arguments: [
        ("", nil), ("  ", nil), ("jo", "jo"), (" jo ", "jo"), ("mira@northwind.studio", nil),
        ("Mira <mira@northwind.studio>", nil), ("mira@northwind.studio, jo; ana", "jo"),
    ] as [(String, String?)])
    func whatIsNoAddressIsNamed(_ typed: String, _ mistake: String?) {
        #expect(Recipients.mistake(in: typed) == mistake)
    }

    @Test func suggestionsLeaveOutWhoIsAlreadyThere() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock {
            $0.contacts = [.init(name: "Jonah Reyes", address: "jonah@northwind.studio"), .init(name: "Joana Silva", address: "joana@riangle.com")]
        }
        let app = Fixture.app(engine)
        await app.start()
        let composer = Composer(kind: .new, from: "g1")
        composer.to = ["jonah@northwind.studio"]
        let people = await app.suggestions(for: "jo", in: composer)
        #expect(people.map(\.email) == ["joana@riangle.com"])
        #expect(await app.suggestions(for: "  ", in: composer).isEmpty)
    }

    // MARK: Drafts

    @Test func aDraftSavesOnceTypingPauses() async {
        let (app, engine, clock) = await started()
        let composer = Composer(kind: .new, from: "g1")
        composer.to = ["mira@northwind.studio"]
        app.composerChanged(composer)
        app.composerChanged(composer)
        app.composerChanged(composer)
        #expect(await eventually { clock.sleeping == 1 })
        #expect(!engine.calls.contains { $0.hasPrefix("saveDraft") })

        clock.advance(by: .milliseconds(2500))
        #expect(await eventually { composer.draftID == "d1" })
        #expect(engine.calls.filter { $0.hasPrefix("saveDraft") } == ["saveDraft g1 new"])
        #expect(!composer.isDirty)

        // The next save goes over the same draft.
        app.composerChanged(composer)
        #expect(await eventually { clock.sleeping == 1 })
        clock.advance(by: .milliseconds(2500))
        #expect(await eventually { engine.calls.contains("saveDraft g1 d1") })
    }

    @Test func attachmentsMakeTheDraftWaitLonger() async {
        let (app, engine, clock) = await started()
        let composer = Composer(kind: .new, from: "g1")
        app.attach([.init(name: "a.pdf", mime: "application/pdf", bytes: Data(count: 10))], to: composer)
        #expect(await eventually { clock.sleeping == 1 })
        clock.advance(by: .milliseconds(2500))
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!engine.calls.contains { $0.hasPrefix("saveDraft") })
        clock.advance(by: .seconds(8))
        #expect(await eventually { engine.calls.contains("saveDraft g1 new") })
    }

    @Test func attachmentsStopAt25MB() async {
        let (app, _, _) = await started()
        let composer = Composer(kind: .new, from: "g1")
        app.attach([.init(name: "big.mov", mime: "video/quicktime", bytes: Data(count: 20 * 1024 * 1024))], to: composer)
        app.attach([.init(name: "more.mov", mime: "video/quicktime", bytes: Data(count: 6 * 1024 * 1024))], to: composer)
        #expect(composer.files.map(\.name) == ["big.mov"])
        #expect(composer.notice == "Attachments can be 25 MB in total.")
    }

    @Test func closingSavesWhatChangedAndDiscardingDeletesTheDraft() async {
        let (app, engine, _) = await started()
        let composer = Composer(kind: .new, from: "g1")
        composer.subject = "Plans"
        app.composerChanged(composer)
        app.presentedComposer = composer
        app.presentedComposer = nil
        #expect(app.composer == nil)
        #expect(await eventually { composer.draftID == "d1" })

        app.discard(composer)
        #expect(await eventually { engine.calls.contains("deleteDraft g1 d1") })
    }

    @Test func anEmptyComposerClosesWithoutADraft() async {
        let (app, engine, _) = await started()
        let composer = Composer(kind: .new, from: "g1")
        app.close(composer)
        try? await Task.sleep(for: .milliseconds(50))
        #expect(!engine.calls.contains { $0.hasPrefix("saveDraft") })
    }

    @Test func changingFromMovesTheDraftOutOfTheOldAccount() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock {
            $0.signatures["g1"] = [SignatureInfo(id: "s-g", accountId: "g1", name: "Work", html: "<div>G</div>", isDefault: true)]
            $0.signatures["i1"] = [SignatureInfo(id: "s-i", accountId: "i1", name: "Home", html: "<div>I</div>", isDefault: true)]
        }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        await app.compose()
        let composer = try! #require(app.composer)
        #expect(composer.from == "g1")
        #expect(composer.signature?.id == "s-g")
        composer.draftID = "d9"

        await app.setFrom("i1", for: composer)
        #expect(composer.from == "i1")
        #expect(composer.signature?.id == "s-i")
        #expect(composer.draftID == nil)
        #expect(app.accountID == "g1")
        #expect(await eventually { engine.calls.contains("deleteDraft g1 d9") })
    }

    @Test func aReplyFromAnotherAccountGoesWithoutItsThreadAndGetsItBackHome() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        let composer = Composer(kind: .reply, from: "g1")
        composer.reply = ReplyRef(threadId: "t1", messageId: "<m1@x>")
        app.present(composer)

        await app.setFrom("i1", for: composer)
        #expect(composer.reply == ReplyRef(threadId: "", messageId: "<m1@x>"))
        #expect(composer.outgoing.reply?.threadId == "")

        await app.setFrom("g1", for: composer)
        #expect(composer.reply == ReplyRef(threadId: "t1", messageId: "<m1@x>"))

        // A new message has no reply to change.
        let new = Composer(kind: .new, from: "g1")
        app.present(new)
        await app.setFrom("i1", for: new)
        #expect(new.reply == nil)
    }

    // MARK: Opening

    @Test func anAnswerStartsWithWhatTheEngineSays() async {
        let (app, engine, _) = await started()
        engine.state.withLock {
            $0.start = DraftStart(
                subject: "Re: Q4", to: ["mira@northwind.studio"], cc: [], bcc: [], quoted: "On …, Mira wrote:", kept: [],
                reply: ReplyRef(threadId: "t1", messageId: "<m1@x>"),
                signature: SignatureInfo(id: "s1", accountId: "g1", name: "Work", html: "<div>L</div>", isDefault: true),
                from: "ana@gmail.com"
            )
        }
        await app.startAnswer(.replyAll, to: MailThread.ID(account: "g1", thread: "t1"))
        let composer = try! #require(app.composer)
        #expect(engine.calls.contains("startAnswer t1 replyAll"))
        #expect(composer.kind == .replyAll)
        #expect(composer.from == "g1")
        #expect(composer.to == ["mira@northwind.studio"])
        #expect(composer.subject == "Re: Q4")
        #expect(composer.reply?.messageId == "<m1@x>")
        #expect(composer.signature?.id == "s1")
    }

    @Test func anAnswerThatFailsSaysSoAndOpensNothing() async {
        let (app, engine, _) = await started()
        engine.fail("startAnswer", with: .Failed(message: "The server said no."))
        await app.startAnswer(.reply, to: MailThread.ID(account: "g1", thread: "t1"))
        #expect(app.composer == nil)
        #expect(app.alert == .failed("The server said no."))
    }

    @Test func aDraftFromDraftsReopens() async {
        let (app, engine, _) = await started()
        engine.state.withLock {
            $0.draft = DraftMessage(id: "d5", threadId: "", to: "a@b.co", cc: "", bcc: "", subject: "Hi", body: "x", quoted: nil, html: "<div>x</div>", attachments: [], reply: nil, from: nil)
        }
        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t5"))
        #expect(app.composer?.draftID == "d5")
        #expect(app.composer?.kind == .draft)
        // Opened from Drafts, it is kept: closing it saves without asking again.
        #expect(app.composer?.isKeptDraft == true)
    }

    @Test func aNewMessageIsNotKeptUntilTheUserSaysSo() async {
        let (app, _, _) = await started()
        await app.compose()
        #expect(app.composer?.isKeptDraft == false)
    }

    @Test func aMailtoLinkOpensANewMessage() async {
        let (app, _, _) = await started()
        #expect(app.openMailto(URL(string: "mailto:ana@example.com?cc=ben@example.com&subject=Lunch&body=Friday%3F")!))
        let composer = try! #require(app.composer)
        #expect(composer.to == ["ana@example.com"])
        #expect(composer.cc == ["ben@example.com"])
        #expect(composer.subject == "Lunch")
        #expect(composer.text == "Friday?")
        #expect(!app.openMailto(URL(string: "https://example.com")!))
    }

    @Test func aMailtoLinksFromIsUsedOnlyForTheUsersOwnAddresses() async throws {
        let alias = NimbraCore.Alias(address: "info@riangle.com", name: "Ana", fromGmail: true)
        let second = NimbraCore.Account(id: "g2", email: "ana@riangle.com", kind: .gmail, isDefault: false, aliases: [alias])
        let off = NimbraCore.Account(id: "i2", email: "ana@off.example", kind: .imap, isDefault: false, aliases: [], off: true)
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail, second, off]))
        await app.start()
        func from(_ address: String) throws -> [String?] {
            #expect(app.openMailto(try #require(URL(string: "mailto:ben@example.com?from=\(address)"))))
            let composer = try #require(app.composer)
            return [composer.from, composer.alias?.address]
        }
        #expect(try from("ANA@RIANGLE.COM") == ["g2", nil])
        #expect(try from("info@riangle.com") == ["g2", "info@riangle.com"])
        #expect(try from("Info%20%3Cinfo@riangle.com%3E") == ["g2", "info@riangle.com"])
        // Anyone else's, one of an account turned off, or none: From as it would be.
        for other in ["ceo@example.com", "ana@off.example", "", "not%20an%20address"] {
            #expect(try from(other) == ["g1", nil], "\(other)")
        }
    }

    @Test func aDraftsSignatureIsTheSavedOneWhosePictureItShows() async {
        let (app, engine, _) = await started()
        let src = "nimbra-sig:" + String(repeating: "a", count: 64)
        let saved = "<div><img src=\"\(src)\"></div>Ana"
        engine.state.withLock { state in
            state.signaturePictures[src] = Data([1, 2, 3])
            state.signatures["g1"] = [SignatureInfo(id: "s1", accountId: "g1", name: "Logo", html: saved, isDefault: true)]
        }
        let shown = await app.signatureShown(saved)
        #expect(shown != saved)
        engine.state.withLock { state in
            state.draft = DraftMessage(
                id: "d1", threadId: "", to: "ben@example.com", cc: "", bcc: "", subject: "Hi", body: "Hi", quoted: nil,
                html: messageHtml(written: "<div>Hi</div>", signature: shown, quoted: nil), attachments: [], reply: nil, from: nil
            )
        }
        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t1"))
        #expect(app.composer?.signature?.id == "s1")
    }

    @Test func unsubscribingByMailPreparesTheListsMessage() async {
        let (app, _, _) = await started()
        await app.startUnsubscribe(to: "leave@list.example", subject: "unsubscribe", body: "", account: "g1")
        let composer = try! #require(app.composer)
        #expect(composer.to == ["leave@list.example"])
        #expect(composer.subject == "unsubscribe")
        #expect(composer.signature == nil)
        #expect(composer.outgoing.body.isEmpty)

        // Never into a message being written.
        await app.startUnsubscribe(to: "other@list.example", subject: "x", body: "", account: "g1")
        #expect(app.composer === composer)
        #expect(app.toast?.text == "Finish or close what you are writing, then tap Unsubscribe again.")
    }

    // MARK: Helpers

    private func started() async -> (AppModel, FakeEngine, TestClock) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        let clock = TestClock()
        app.clock = clock.clock
        await app.start()
        return (app, engine, clock)
    }
}
