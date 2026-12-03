import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Editing a saved draft again keeps its own quote exactly as it was, once; Drafts shows
/// what was last saved; a draft that is gone takes its row with it. No network.
@MainActor
struct DraftEditingTests {
    /// A reply as Gmail's web app saves it: its own wrapper, then its quote block.
    private static let quote = "<div class=\"gmail_quote gmail_quote_container\"><div dir=\"ltr\" class=\"gmail_attr\">On Fri, 27 Nov 2026 at 11:54, Kristina &lt;kristina@example.com&gt; wrote:<br></div><blockquote class=\"gmail_quote\"><div>1x <b>C-01</b></div></blockquote></div>"
    private static let gmail = "<div dir=\"ltr\"><div>1x PLA</div><div>16kg</div></div><br>" + quote
    private static let quotedText = "On Fri, 27 Nov 2026 at 11:54, Kristina <kristina@example.com> wrote:\n> 1x C-01"

    private static func draft(html: String) -> DraftMessage {
        DraftMessage(
            id: "d1", threadId: "", to: "kristina@example.com", cc: "", bcc: "", subject: "Re: Order", body: "1x PLA\n16kg\n\n" + quotedText,
            quoted: quotedText, html: html, attachments: [], reply: nil, from: nil
        )
    }

    @Test func aGmailDraftSavedThreeTimesKeepsOneQuoteByteForByte() throws {
        var html = Self.gmail
        for edit in ["test", "test 123", "again"] {
            let composer = Composer(draft: Self.draft(html: html), from: "g1")
            #expect(composer.quoteHtml == Self.quote)
            composer.written += "<div>\(edit)</div>"
            html = try #require(composer.outgoing.html)
        }
        #expect(html.components(separatedBy: Self.quote).count == 2)
        #expect(html.hasSuffix("<br>" + Self.quote))
        // One wrapper and no empty lines added by the saves.
        #expect(html == "<div dir=\"ltr\"><div>1x PLA</div><div>16kg</div><div>test</div><div>test 123</div><div>again</div></div><br>" + Self.quote)
        // The text part still has the quote as text, once.
        let composer = Composer(draft: Self.draft(html: html), from: "g1")
        #expect(composer.outgoing.body.components(separatedBy: "wrote:").count == 2)
    }

    @Test func aDraftSavedUnchangedComesBackTheSame() throws {
        let composer = Composer(draft: Self.draft(html: Self.gmail), from: "g1")
        #expect(composer.outgoing.html == Self.gmail)
    }

    @Test func aNewMessageStillQuotesFromText() {
        let composer = Composer(kind: .reply, from: "g1")
        composer.written = "<div>Yes.</div>"
        composer.quoted = "Kristina wrote:\n> Lunch?"
        #expect(composer.quoteHtml == nil)
        #expect(composer.outgoing.html == messageHtml(written: "<div>Yes.</div>", signature: nil, quoted: "Kristina wrote:\n> Lunch?"))
    }

    // MARK: Drafts

    private func started() async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        return (app, engine)
    }

    @Test func closingAnEditedDraftListsDraftsAgain() async {
        let (app, engine) = await started()
        let drafts = ListingKey(account: "g1", mailbox: .drafts)
        await app.show(drafts)
        engine.state.withLock { $0.draft = Self.draft(html: Self.gmail) }
        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t1"))
        let composer = try! #require(app.composer)
        composer.written += "<div>more</div>"
        composer.text += "\nmore"
        composer.changed()
        let refreshes = engine.calls.filter { $0 == "refresh g1" }.count

        app.close(composer)
        #expect(await eventually { engine.calls.filter { $0 == "refresh g1" }.count > refreshes })
        #expect(engine.state.withLock { $0.savedDrafts.count } == 1)
    }

    @Test func aDraftThatIsGoneTakesItsRowOutOfDrafts() async {
        let (app, engine) = await started()
        let drafts = ListingKey(account: "g1", mailbox: .drafts)
        let gone = MailThread.ID(account: "g1", thread: "t9")
        app.listings[drafts] = Listing(threads: [
            MailThread(id: gone, subject: "Re: Order", sender: Person(name: "Ana", email: "ana@gmail.com"), snippet: "", date: .now, messageCount: 1),
        ])
        engine.fail("draftForThread", with: .Failed(message: "That draft is no longer in Gmail."))

        await app.openDraft(thread: gone)

        #expect(app.composer == nil)
        #expect(app.alert == nil)
        #expect(app.listings[drafts]?.threads.contains { $0.id == gone } != true)
        #expect(engine.calls.contains("refresh g1"))
    }

    @Test func aDraftSavedIntoANewThreadOpensByItsIDFromEitherRow() async throws {
        let (app, engine) = await started()
        engine.state.withLock { $0.draft = Self.draft(html: Self.gmail) }
        let listed = MailThread.ID(account: "g1", thread: "t9")
        await app.openDraft(thread: listed)
        let composer = try #require(app.composer)
        #expect(composer.listedAs == listed)
        composer.text += "\nmore"
        composer.changed()

        // Gmail answers the save with a new thread (`t1`), as for a draft that is not a reply.
        await app.saveDraft(composer)
        let moved = MailThread.ID(account: "g1", thread: "t1")
        #expect(composer.draftID == "d1")
        #expect(composer.listedAs == moved)

        // The row still listed under the old thread, and the one listed again, open it by id.
        await app.openDraft(thread: listed)
        await app.openDraft(thread: moved)
        #expect(engine.calls.filter { $0 == "draftByID d1" }.count == 2)
        #expect(engine.calls.filter { $0.hasPrefix("draft t") }.count == 1)
    }

    @Test func aNewMessageSavedThenReopenedFromDraftsOpensByItsID() async throws {
        let (app, engine) = await started()
        engine.state.withLock { $0.draft = Self.draft(html: Self.gmail) }
        let composer = Composer(kind: .new, from: "g1")
        composer.text = "Hello"
        composer.changed()
        await app.saveDraft(composer)
        #expect(composer.draftID == "d1")

        await app.openDraft(thread: MailThread.ID(account: "g1", thread: "t1"))
        #expect(engine.calls.contains("draftByID d1"))
        #expect(!engine.calls.contains { $0.hasPrefix("draft t") })
    }

    @Test func aSavedDraftGoneByItsIDIsForgotten() async {
        let (app, engine) = await started()
        let composer = Composer(kind: .new, from: "g1")
        composer.text = "Hello"
        composer.changed()
        await app.saveDraft(composer)
        let thread = MailThread.ID(account: "g1", thread: "t1")
        #expect(app.savedDrafts[thread] == "d1")
        engine.fail("draft", with: .NotFound)

        await app.openDraft(thread: thread)

        #expect(app.composer == nil)
        #expect(app.alert == nil)
        #expect(app.savedDrafts.isEmpty)
    }

    @Test func aDraftIsForgottenOnceSentDiscardedOrItsAccountRemoved() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.undoSendSeconds = 0 }
        let thread = MailThread.ID(account: "g1", thread: "t1")
        func saved() async -> Composer {
            let composer = Composer(kind: .new, from: "g1")
            composer.to = ["ana@example.com"]
            composer.text = "Hello"
            composer.changed()
            await app.saveDraft(composer)
            return composer
        }

        let sent = await saved()
        #expect(app.savedDrafts[thread] != nil)
        await app.send(sent)
        #expect(app.savedDrafts.isEmpty)

        let discarded = await saved()
        #expect(!app.savedDrafts.isEmpty)
        app.discard(discarded)
        #expect(await eventually { app.savedDrafts.isEmpty })

        _ = await saved()
        #expect(!app.savedDrafts.isEmpty)
        await app.removeAccount("g1")
        #expect(app.savedDrafts.isEmpty)
    }

    @Test(arguments: [
        (MailError.notFound, true), (.failed("That draft is no longer in Gmail."), true), (.failed("No."), false), (.offline, false),
    ])
    func whatCountsAsAGoneDraft(error: MailError, gone: Bool) {
        #expect(AppModel.isDraftGone(error) == gone)
    }
}
