import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The message being written, kept on this iPhone while Nimbra may be closed by iOS: as last
/// written, offered once by the next launch, and gone as soon as it is saved, sent or deleted.
@MainActor
struct KeptOpenMessagesTests {
    // MARK: Leaving the front

    @Test func leavingNimbraKeepsWhatIsBeingWritten() async {
        let (app, _, _, store) = await writingApp()
        let composer = writing(app)
        await app.enteredBackground()
        #expect(store.load().drafts.map(\.text) == ["Friday?"])
        #expect(app.composer === composer)
        // Written on and left again: one copy, the last.
        write("Friday at one?", in: composer, app)
        await app.enteredBackground()
        #expect(store.load().drafts.map(\.text) == ["Friday at one?"])
    }

    @Test func leavingNimbraSavesItToDraftsToo() async {
        let (app, engine, _, store) = await writingApp()
        writing(app)
        await app.enteredBackground()
        await app.saveOpenMessage()
        #expect(engine.state.withLock { $0.savedDrafts.map(\.subject) } == ["Lunch"])
        #expect(store.load().drafts.isEmpty)
    }

    @Test func nothingWrittenOrEverythingSavedKeepsNothing() async {
        let (app, _, _, store) = await writingApp()
        app.composer = Composer(kind: .new, from: "g1")
        await app.enteredBackground()
        #expect(store.load().drafts.isEmpty)
        let composer = writing(app)
        await app.saveDraft(composer)
        await app.enteredBackground()
        #expect(store.load().drafts.isEmpty)
    }

    @Test func oneStillClosingIsKeptAndNotOffered() async {
        let (app, engine, _, store) = await writingApp()
        engine.fail("saveDraft", with: .Offline, times: 50)
        app.close(writing(app))
        await app.enteredBackground()
        #expect(store.load().drafts.map(\.wasOpen) == [false])
        let (again, _, _, _) = await writingApp(store: store, isOffline: true)
        await again.catchUpOutbox()
        #expect(again.toast == nil)
        #expect(again.heldDrafts.count == 1)
    }

    @Test func emptiedItIsNotKeptAnyMore() async {
        let (app, _, _, store) = await writingApp()
        let composer = writing(app)
        await app.enteredBackground()
        composer.to = []
        composer.subject = ""
        write("", in: composer, app)
        app.close(composer)
        #expect(await eventually { store.load().drafts.isEmpty })
    }

    // MARK: Refused saves

    @Test func aRefusedSaveKeepsItAtMostEveryFiveSeconds() async {
        let (app, engine, clock, store) = await writingApp()
        engine.fail("saveDraft", with: .Offline, times: 50)
        let composer = writing(app)
        await app.saveDraft(composer)
        #expect(await eventually { store.load().drafts.map(\.text) == ["Friday?"] })
        write("Friday at one?", in: composer, app)
        await app.saveDraft(composer)
        clock.advance(by: .seconds(1))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(store.load().drafts.map(\.text) == ["Friday?"])
        // Not forgotten: written once the five seconds are over.
        #expect(await eventually {
            clock.advance(by: .seconds(1))
            return store.load().drafts.map(\.text) == ["Friday at one?"]
        })
        // Nothing is said, and it stays open.
        #expect(app.composer === composer)
        #expect(app.toast == nil)
        // Back online, the next save leaves nothing here.
        engine.state.withLock { $0.failures = [:] }
        await app.saveDraft(composer)
        #expect(store.load().drafts.isEmpty)
    }

    @Test func sentOrDeletedItIsGoneAndNotWrittenAgain() async {
        for isSent in [true, false] {
            let (app, engine, clock, store) = await writingApp()
            engine.fail("saveDraft", with: .Offline, times: 50)
            let composer = writing(app)
            await app.saveDraft(composer)
            #expect(await eventually { store.load().drafts.count == 1 })
            // One more writing is waiting for its time.
            write("Friday at one?", in: composer, app)
            await app.saveDraft(composer)
            if isSent { await app.send(composer) } else { app.discard(composer) }
            clock.advance(by: .seconds(30))
            await app.enteredBackground()
            try? await Task.sleep(for: .milliseconds(100))
            #expect(store.load().drafts.isEmpty, "sent: \(isSent)")
        }
    }

    // MARK: The next launch

    @Test func theNextLaunchOffersItOnceAndOpensIt() async throws {
        let store = await closedByIOS()
        let (app, _, _, _) = await writingApp(store: store, isOffline: true)
        #expect(app.composer == nil)
        await app.catchUpOutbox()
        #expect(app.toast?.text == "Your unsent message was kept.")
        let action = try #require(app.toast?.action)
        #expect(!action.isUndo)
        await app.run(action)
        #expect(app.composer?.subject == "Lunch")
        #expect(app.composer?.text == "Friday?")
        #expect(app.composer?.to == ["ana@example.com"])
        #expect(app.heldDrafts.isEmpty)
        #expect(app.toast == nil)
        await app.catchUpOutbox()
        #expect(app.toast == nil)
        // Closed by iOS again, it is still there.
        #expect(store.load().drafts.count == 1)
    }

    @Test func leftAloneItIsSavedToDraftsLikeAnyOther() async {
        let store = await closedByIOS()
        let (app, engine, _, _) = await writingApp(store: store)
        await app.catchUpOutbox()
        #expect(app.toast?.text == "Your unsent message was kept.")
        #expect(engine.state.withLock { $0.savedDrafts.map(\.subject) } == ["Lunch"])
        #expect(store.load().drafts.isEmpty)
        #expect(app.composer == nil)
    }

    /// Online it is saved while the toast is up: Open still opens it, over that draft.
    @Test func openedAfterItWasSavedItGoesOnWithThatDraft() async throws {
        let store = await closedByIOS()
        let (app, engine, _, _) = await writingApp(store: store)
        await app.catchUpOutbox()
        await app.run(try #require(app.toast?.action))
        let composer = try #require(app.composer)
        let draft = try #require(composer.draftID)
        write("Friday at one?", in: composer, app)
        await app.saveDraft(composer)
        #expect(engine.calls.contains("saveDraft g1 \(draft)"))
    }

    @Test func itIsNotOfferedOverAnotherMessage() async {
        let store = await closedByIOS()
        let (app, _, _, _) = await writingApp(store: store, isOffline: true)
        app.composer = Composer(kind: .new, from: "g1")
        await app.catchUpOutbox()
        #expect(app.toast == nil)
        app.composer = nil
        await app.catchUpOutbox()
        #expect(app.toast?.text == "Your unsent message was kept.")
    }

    @Test func aScheduledMessageKeepsItsTime() async throws {
        let store = Self.store()
        let (app, _, _, _) = await writingApp(store: store)
        let composer = writing(app)
        let time = Date(milliseconds: 1_800_000_900_000)
        composer.draftID = "d1"
        composer.scheduledFor = time
        composer.scheduledTo = composer.addressees
        await app.enteredBackground()
        let (again, _, _, _) = await writingApp(store: store, isOffline: true)
        let kept = try #require(again.heldDrafts.first)
        #expect(kept.scheduledFor == time)
        #expect(kept.draftID == "d1")
        #expect(kept.isScheduled)
    }

    // MARK: What could go wrong in between

    /// iOS starts Nimbra in the background: what is due waits for its kept changes.
    @Test func aBackgroundRefreshSendsNothingWithoutItsKeptChanges() async throws {
        let (app, _, _, store) = await writingApp()
        let composer = writing(app)
        composer.draftID = "d1"
        composer.scheduledFor = Date(milliseconds: 1_799_999_000_000)
        composer.scheduledTo = composer.addressees
        await app.enteredBackground()
        for isLocked in [false, true] {
            let (again, engine, _, _) = await writingApp(store: store, isOffline: true)
            again.heldDrafts = []
            again.areHeldDraftsRestored = false
            let folder = try #require(store.folder)
            let file = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
            if isLocked { try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path(percentEncoded: false)) }
            let before = engine.calls.count { $0.hasPrefix("sendDue ") }
            await again.catchUpOutbox(inBackground: true)
            #expect(engine.calls.count { $0.hasPrefix("sendDue ") } == before, "locked: \(isLocked)")
            #expect(again.toast == nil)
        }
    }

    /// The copy says which draft it is as soon as there is one: no second draft after a launch.
    @Test func aSaveWithMoreToSaveWritesItsDraftDown() async throws {
        let (app, engine, _, store) = await writingApp()
        let composer = writing(app)
        await app.enteredBackground()
        #expect(store.load().drafts.first?.draftID == nil)
        let gate = DispatchSemaphore(value: 0)
        engine.state.withLock { $0.saveGate = gate }
        let saving = Task { await app.saveDraft(composer) }
        #expect(await eventually { composer.isSaving })
        write("Friday at one?", in: composer, app)
        gate.signal()
        await saving.value
        let draft = try #require(composer.draftID)
        try #require(composer.needsSave)
        // The clock stands still: not after five seconds.
        #expect(await eventually { store.load().drafts.first?.draftID == draft })
        #expect(store.load().drafts.first?.text == "Friday at one?")
    }

    @Test func leavingWaitsForACopyBeingWritten() async {
        let (app, _, _, store) = await writingApp()
        let composer = writing(app)
        composer.files = [Composer.File(name: "a.pdf", mime: "application/pdf", bytes: Data(repeating: 1, count: 20_000_000))]
        composer.changed()
        app.startKeeping(composer)
        await app.enteredBackground()
        #expect(store.load().drafts.first?.files.first?.bytes.count == 20_000_000)
    }

    @Test func openDoesNotBringBackOneThatWasDeleted() async throws {
        let store = await closedByIOS()
        let (app, engine, clock, _) = await writingApp(store: store)
        engine.fail("saveDraft", with: .Failed(message: "no"), times: 50)
        let catching = Task { await app.catchUpOutbox() }
        #expect(await eventually { app.toast?.action != nil })
        let action = try #require(app.toast?.action)
        #expect(await eventually { clock.advance(by: .milliseconds(100)); return app.composer != nil })
        app.discard(try #require(app.composer))
        await app.run(action)
        #expect(app.composer == nil)
        catching.cancel()
        await catching.value
    }

    @Test func attachmentsLeftWithoutTheirMessageGo() async throws {
        let store = Self.store()
        let folder = try #require(store.folder)
        let left = folder.appending(path: "\(UUID().uuidString).files", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try Data([1]).write(to: left.appending(path: UUID().uuidString))
        // One written since the launch may be about to have its message.
        store.removeLeftovers(before: .now.addingTimeInterval(-60))
        #expect(FileManager.default.fileExists(atPath: left.path(percentEncoded: false)))
        _ = await writingApp(store: store)
        #expect(!FileManager.default.fileExists(atPath: left.path(percentEncoded: false)))
    }

    @Test func emptiedWhileOpenItsCopyGoes() async {
        let (app, _, _, store) = await writingApp()
        let composer = writing(app)
        await app.enteredBackground()
        #expect(store.load().drafts.count == 1)
        composer.to = []
        composer.subject = ""
        write("", in: composer, app)
        await app.saveDraft(composer)
        #expect(store.load().drafts.isEmpty)
        #expect(app.composer === composer)
    }

    // MARK: Attachments

    @Test func attachmentsAreWrittenOnceAndComeBack() async throws {
        let (app, _, _, store) = await writingApp()
        let composer = writing(app)
        composer.files = [file("a.pdf", 1), file("b.pdf", 2)]
        composer.changed()
        await app.enteredBackground()
        let folder = try #require(attachments(store))
        let first = folder.appending(path: composer.files[0].id.uuidString)
        let written = try number(first)
        #expect(try FileManager.default.attributesOfItem(atPath: first.path(percentEncoded: false))[.posixPermissions] as? Int == 0o600)
        // Written again without touching the file that stays; the one taken out goes.
        composer.files.removeLast()
        write("Friday at one?", in: composer, app)
        await app.enteredBackground()
        #expect(try number(first) == written)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false)).count == 1)
        let (again, _, _, _) = await writingApp(store: store, isOffline: true)
        #expect(again.heldDrafts.first?.files == composer.files)
        #expect(again.heldDrafts.first?.text == "Friday at one?")
        app.discard(composer)
        #expect(attachments(store) == nil)
    }

    /// As an earlier version kept it: its files inside it, and no word on whether it was open.
    @Test func oneAnEarlierVersionKeptIsStillRead() async throws {
        let store = Self.store()
        let composer = Composer(kind: .new, from: "g1")
        composer.subject = "Lunch"
        composer.files = [file("a.pdf", 1)]
        var draft = HeldDraft(composer, id: UUID())
        draft.wasOpen = nil
        draft.files[0].id = nil
        #expect(store.keep(draft))
        let (app, _, _, _) = await writingApp(store: store, isOffline: true)
        #expect(app.heldDrafts.first?.files.first?.bytes == composer.files[0].bytes)
        await app.catchUpOutbox()
        #expect(app.toast == nil)
    }

    // MARK: Fixtures

    private static func store() -> HeldDraftStore {
        HeldDraftStore(folder: FileManager.default.temporaryDirectory.appending(path: "held-\(UUID().uuidString)", directoryHint: .isDirectory))
    }

    private func writingApp(
        store: HeldDraftStore = store(), isOffline: Bool = false
    ) async -> (AppModel, FakeEngine, TestClock, HeldDraftStore) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.undoSendSeconds = 0 }
        if isOffline { engine.fail("saveDraft", with: .Offline, times: 50) }
        let clock = TestClock()
        let app = Fixture.app(engine)
        app.clock = clock.clock
        app.heldDraftStore = store
        await app.start()
        return (app, engine, clock, store)
    }

    /// What is on disk once iOS closed Nimbra over a message being written offline.
    private func closedByIOS() async -> HeldDraftStore {
        let (app, _, _, store) = await writingApp(isOffline: true)
        writing(app)
        await app.enteredBackground()
        return store
    }

    @discardableResult
    private func writing(_ app: AppModel) -> Composer {
        let composer = Composer(kind: .new, from: "g1")
        composer.to = ["ana@example.com"]
        composer.subject = "Lunch"
        app.composer = composer
        write("Friday?", in: composer, app)
        return composer
    }

    private func write(_ text: String, in composer: Composer, _ app: AppModel) {
        composer.written = "<div>\(text)</div>"
        composer.text = text
        composer.changed()
    }

    private func file(_ name: String, _ byte: UInt8) -> Composer.File {
        Composer.File(name: name, mime: "application/pdf", bytes: Data(repeating: byte, count: 1000))
    }

    private func attachments(_ store: HeldDraftStore) -> URL? {
        let all = store.folder.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) }
        return all?.first { $0.pathExtension == "files" }
    }

    /// The file's number on disk: another one each time it is written.
    private func number(_ file: URL) throws -> Int? {
        try FileManager.default.attributesOfItem(atPath: file.path(percentEncoded: false))[.systemFileNumber] as? Int
    }
}
