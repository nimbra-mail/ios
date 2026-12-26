import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Mail templates: the list, what is put into a message, saving, renaming, deleting and Undo.
@MainActor
struct TemplatesTests {
    private let thanks = MailTemplate(
        id: "t1", name: "Thanks for the call", subject: "Thank you for your time", html: "<div>Thank you for your time today.</div>"
    )
    private let quote = MailTemplate(id: "t2", name: "Quote follow-up", subject: "Your quote", html: "<div>Did you receive our quote?</div>")
    private let notes = MailTemplate(
        id: "t3", name: "Meeting notes", subject: "Notes from the studio",
        html: "<div>Here is what we decided:</div><ul><li>Launch on December 9</li><li>One more round of tests</li></ul><div>Tell me if I missed something.</div>"
    )

    // MARK: The list

    @Test func theListIsReadInTheOrderTheyWereMadeAndCounted() async {
        let (app, _) = await started()
        #expect(app.templates.map(\.name) == ["Thanks for the call", "Quote follow-up", "Meeting notes"])
        #expect(app.templates.count == 3)
    }

    @Test func aRowShowsTheStartOfTheMessageOnOneLine() async {
        let (app, _) = await started()
        #expect(app.templates[2].preview == "Here is what we decided: Launch on December 9, One more round of tests. Tell me if I missed something.")
        let picture = SavedTemplate(MailTemplate(id: "p", name: "Map", subject: "", html: "<div>Here:</div><img src=\"data:image/png;base64,AAAA\"><div>Ring twice.</div>"))
        #expect(picture.preview == "Here: Ring twice.")
    }

    @Test func aReadOvertakenByAChangeKeepsNothing() async {
        let (app, engine) = await started()
        let gate = DispatchSemaphore(value: 0)
        let (reads, reading) = AsyncStream.makeStream(of: Void.self)
        engine.state.withLock { state in
            state.templatesGate = gate
            state.templatesStarted = reading
        }
        let slow = Task { await app.loadTemplates() }
        for await _ in reads { break }
        engine.state.withLock { state in
            state.templatesGate = nil
            state.templatesStarted = nil
        }
        _ = await app.deleteTemplate("t1")
        gate.signal()
        await slow.value
        #expect(app.templates.map(\.id) == ["t2", "t3"])
    }

    @Test func importingASettingsBackupReadsThemAgain() async {
        let (app, engine) = await started()
        let review = BackupReview(accounts: [], added: [], missing: [])
        let added = MailTemplate(id: "t9", name: "Away", subject: "", html: "<div>Back on Monday.</div>")
        engine.state.withLock { state in
            state.backupReview = review
            state.backupTemplates = [added]
        }
        await app.importSettingsBackup(PendingBackupImport(name: "Settings.json", bytes: Data("{}".utf8), review: review))
        #expect(app.templates.map(\.name).last == "Away")
        #expect(app.templates.count == 4)
    }

    // MARK: Search

    @Test func searchLooksAtTheNameAndTheSubjectOnly() async {
        let (app, _) = await started()
        let shelf = TemplateShelf()
        shelf.query = " STUDIO "
        #expect(names(shelf, app) == ["Meeting notes"])
        shelf.query = "quote"
        #expect(names(shelf, app) == ["Quote follow-up"])
        // In a message, not in a name or a subject.
        shelf.query = "December"
        #expect(names(shelf, app).isEmpty)
        shelf.query = ""
        #expect(names(shelf, app).count == 3)
    }

    // MARK: Into a message

    @Test func aTemplateGivesItsSubjectOnlyToAMessageWithNone() {
        let new = Composer(kind: .new, from: "g1")
        new.subject = "  "
        new.takeSubject(of: thanks)
        #expect(new.subject == "Thank you for your time")

        let reply = Composer(kind: .reply, from: "g1")
        reply.subject = "Re: Lisbon offsite"
        reply.takeSubject(of: thanks)
        #expect(reply.subject == "Re: Lisbon offsite")
    }

    @Test func aTemplateStartsANewMessageFromTheDefaultAddress() async throws {
        let (app, _) = await started()
        await app.compose(from: notes)
        let composer = try #require(app.composer)
        #expect(composer.kind == .new)
        #expect(composer.from == app.defaultFrom)
        #expect(composer.to.isEmpty)
        #expect(composer.subject == "Notes from the studio")
        #expect(composer.written == notes.html)
        // Its text part goes out with it, even sent untouched.
        #expect(composer.outgoing.body.contains("Launch on December 9"))
        // Closing it asks, and swiping it away keeps it.
        #expect(composer.hasContent)
        #expect(composer.needsSave)
    }

    @Test func aPictureGoesOutWithTheMessage() {
        let composer = Composer(kind: .new, from: "g1")
        composer.start(from: MailTemplate(id: "p", name: "Map", subject: "", html: "<div><img src=\"data:image/png;base64,AAAA\"></div>"))
        #expect(composer.outgoing.html?.contains("src=\"data:image/png;base64,AAAA\"") == true)
        #expect(composer.hasContent)
        #expect(composer.isWritten)
    }

    // MARK: Saving

    @Test func whatIsWrittenIsSavedWithItsSubjectAndNothingElse() async throws {
        let (app, _) = await started()
        let composer = written()
        composer.to = ["mira@example.com"]
        composer.signature = .init(id: "s", html: "<div>Ana</div>")
        composer.signatureText = "Ana"
        composer.quoted = "On Monday, Mira wrote:\n> Hello"
        #expect(try await app.saveTemplate(named: "Workshop", of: composer).get() == "Workshop")
        let kept = try #require(app.templates.last?.kept)
        #expect(app.templates.count == 4)
        #expect(kept.subject == "Workshop on January 14")
        #expect(kept.html == composer.written)
    }

    @Test func savingUnderATakenNameSaysSoAndReplacesInItsPlace() async throws {
        let (app, _) = await started()
        #expect(await app.replacesTemplate(named: "  quote   FOLLOW-UP "))
        #expect(await app.replacesTemplate(named: "Quote") == false)
        _ = try await app.saveTemplate(named: "Quote follow-up", of: written()).get()
        #expect(app.templates.map(\.id) == ["t1", "t2", "t3"])
        #expect(app.templates[1].kept.subject == "Workshop on January 14")
    }

    @Test func withoutANameItIsUntitledWhichIsReplacedNext() async throws {
        let (app, _) = await started()
        #expect(await app.replacesTemplate(named: " ") == false)
        #expect(try await app.saveTemplate(named: " ", of: written()).get() == "Untitled")
        #expect(await app.replacesTemplate(named: ""))
        _ = try await app.saveTemplate(named: "", of: written()).get()
        #expect(app.templates.count == 4)
    }

    @Test func theNameStartsAsTheSubjectElseTheFirstLine() {
        let composer = written()
        #expect(composer.templateName == "Workshop on January 14")
        composer.subject = " "
        #expect(composer.templateName == "Hi Mira,")
        composer.subject = String(repeating: "a", count: 140)
        #expect(composer.templateName.count == 100)
    }

    @Test func onlyWhatIsInTheMessageCountsAsWritten() {
        let composer = Composer(kind: .reply, from: "g1")
        composer.subject = "Re: Lisbon"
        composer.signature = .init(id: "s", html: "<div>Ana</div>")
        composer.signatureText = "Ana"
        composer.quoted = "Ana wrote:\n> Hello"
        composer.written = "<div><br></div>"
        #expect(!composer.isWritten)
        composer.written = "<div><img src=\"data:image/png;base64,AAAA\"></div>"
        #expect(composer.isWritten)
        // A draft opened again, before it is edited.
        composer.written = "<div>Hi</div>"
        #expect(composer.isWritten)
    }

    @Test func eachRefusalSaysWhyAndKeepsTheListAsItWas() async {
        let (app, engine) = await started()
        let composer = written()

        composer.written = "<div><br></div>"
        #expect(await app.saveTemplate(named: "Empty", of: composer).failure == .Empty)

        composer.written = "<div>\(String(repeating: "a", count: TemplateBook.mostBytes))</div>"
        let large = await app.saveTemplate(named: "Large", of: composer).failure
        #expect(large?.words == "Too large for a template. Take out a picture and try again.")

        let half = "<div>\(String(repeating: "a", count: TemplateBook.mostBytes - 100))</div>"
        engine.state.withLock { state in
            for name in ["One", "Two"] {
                state.templateBook.templates.append(MailTemplate(id: name, name: name, subject: "", html: half))
            }
        }
        composer.written = "<div>\(String(repeating: "b", count: 1000))</div>"
        let room = await app.saveTemplate(named: "Room", of: composer).failure
        #expect(room?.words == "Your templates have no room left. Delete one in Mailboxes › Templates.")

        engine.state.withLock { state in
            state.templateBook.templates = (0..<100).map { MailTemplate(id: "\($0)", name: "N\($0)", subject: "", html: "<div>x</div>") }
        }
        let full = await app.saveTemplate(named: "Full", of: composer).failure
        #expect(full?.words == "You can have 100 templates. Delete one in Mailboxes › Templates.")
        #expect(app.templates.count == 100)
        // Replacing one still works.
        #expect(await app.saveTemplate(named: "n5", of: composer).failure == nil)

        engine.fail("saveTemplate", with: .Failed(message: "The disk is full."))
        #expect(await app.saveTemplate(named: "Disk", of: composer).failure?.words == "The disk is full.")
        // Said where it was asked, never in an alert.
        #expect(app.alert == nil)
    }

    // MARK: Renaming

    @Test func renamingRefusesATakenNameAndIgnoresAnEmptyOne() async {
        let (app, _) = await started()
        #expect(await app.renameTemplate("t2", to: "MEETING notes").failure?.words == "Another template has this name.")
        #expect(app.templates[1].name == "Quote follow-up")
        #expect(await app.renameTemplate("t2", to: "  ").failure == nil)
        #expect(app.templates[1].name == "Quote follow-up")
        #expect(await app.renameTemplate("t2", to: "quote Follow-Up").failure == nil)
        #expect(app.templates[1].name == "quote Follow-Up")
    }

    // MARK: Deleting and Undo

    @Test func aDeletedTemplateLeavesUndoInItsPlace() async {
        let (app, _) = await started()
        let shelf = TemplateShelf()
        #expect(await shelf.delete(app.templates[1], in: app) == nil)
        #expect(app.templates.map(\.id) == ["t1", "t3"])
        #expect(shelf.rows(of: app.templates).map(\.id) == ["t1", "deleted-t2", "t3"])
        await shelf.undo(in: app)
        #expect(app.templates.map(\.id) == ["t1", "t2", "t3"])
        #expect(shelf.rows(of: app.templates).map(\.id) == ["t1", "t2", "t3"])
    }

    @Test func theLastOneDeletedHasUndoAtTheEnd() async {
        let (app, _) = await started()
        let shelf = TemplateShelf()
        _ = await shelf.delete(app.templates[2], in: app)
        #expect(shelf.rows(of: app.templates).map(\.id) == ["t1", "t2", "deleted-t3"])
    }

    @Test func somethingElseDoneInTheListEndsUndo() async {
        let (app, _) = await started()
        let shelf = TemplateShelf()
        _ = await shelf.delete(app.templates[0], in: app)
        shelf.query = "notes"
        #expect(shelf.deleted == nil)
        #expect(shelf.rows(of: app.templates).map(\.id) == ["t3"])
    }

    @Test func undoRefusedSaysWhyAndCanBeTriedAgain() async throws {
        let (app, _) = await started()
        let shelf = TemplateShelf()
        _ = await shelf.delete(app.templates[1], in: app)
        _ = try await app.saveTemplate(named: "Quote follow-up", of: written()).get()
        await shelf.undo(in: app)
        #expect(shelf.refusal == "Another template has this name.")
        #expect(shelf.rows(of: app.templates).contains { $0.id == "deleted-t2" })
        // The name is free again.
        let other = try #require(app.templates.last)
        _ = await app.renameTemplate(other.id, to: "Workshop")
        await shelf.undo(in: app)
        #expect(shelf.refusal == nil)
        #expect(app.templates.map(\.name) == ["Thanks for the call", "Quote follow-up", "Meeting notes", "Workshop"])
    }

    @Test func aDeletionThatFailsKeepsTheTemplateAndSaysWhy() async {
        let (app, engine) = await started()
        engine.fail("deleteTemplate", with: .Failed(message: "The disk is full."))
        let shelf = TemplateShelf()
        #expect(await shelf.delete(app.templates[0], in: app) == "The disk is full.")
        #expect(shelf.deleted == nil)
        #expect(app.templates.count == 3)
    }

    // MARK: Parts

    private func names(_ shelf: TemplateShelf, _ app: AppModel) -> [String] {
        shelf.rows(of: app.templates).map { row in
            switch row {
            case .template(let template): template.name
            case .deleted(_, let name): "deleted \(name)"
            }
        }
    }

    private func written() -> Composer {
        let composer = Composer(kind: .new, from: "g1")
        composer.subject = "Workshop on January 14"
        composer.written = "<div>Hi Mira,</div><div><br></div><div>The workshop is on <b>January 14</b>.</div>"
        composer.text = "Hi Mira,\n\nThe workshop is on January 14."
        return composer
    }

    private func started() async -> (AppModel, FakeEngine) {
        let engine = FakeEngine()
        let kept = [thanks, quote, notes]
        engine.state.withLock { state in
            state.accounts = [Fixture.gmail, Fixture.imap]
            state.templateBook = TemplateBook(kept)
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.loadTemplates()
        return (app, engine)
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { error } else { nil }
    }
}
