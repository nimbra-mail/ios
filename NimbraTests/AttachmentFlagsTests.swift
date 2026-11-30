import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Paperclips on rows: Gmail's rows are asked about in the background, a run at a time,
/// once per thread and date; IMAP rows already say. No network.
@MainActor
struct AttachmentFlagsTests {
    @Test func gmailRowsThatDoNotSayAreAskedOnceAndGetTheirPaperclip() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let inbox = ListingKey(account: "g1", mailbox: .inbox)
        engine.state.withLock {
            $0.cached[inbox] = [Fixture.row("a"), Fixture.row("b"), Fixture.row("c")]
            $0.withFiles = ["b"]
        }
        let app = Fixture.app(engine)
        await app.start()

        #expect(await eventually { app.inboxThreads.allSatisfy { $0.hasAttachments != nil } })
        #expect(app.inboxThreads.map(\.hasAttachments) == [false, true, false])
        // Listed again from the device (no answer in the rows): the answers stay, unasked.
        await app.refresh(inbox)
        #expect(app.inboxThreads.map(\.hasAttachments) == [false, true, false])
        #expect(await eventually { app.filesAsking.isEmpty })
        #expect(engine.state.withLock { $0.filesAsked } == [["a", "b", "c"]])
    }

    @Test func rowsOfAnAccountWithItsOwnServersAreNotAsked() async {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("a")] }
        let app = Fixture.app(engine)
        await app.start()
        try? await Task.sleep(for: .milliseconds(50))
        #expect(engine.state.withLock { $0.filesAsked }.isEmpty)
        #expect(app.inboxThreads.first?.hasAttachments == nil)
    }

    @Test func theNextRunIsTheFirstWithARowNotAskedAboutAtItsDate() {
        let rows: [Nimbra.MailThread] = (0..<120).map { (n: Int) -> Nimbra.MailThread in
            let says: Bool? = n == 70 || n == 110 ? nil : false
            let date = Date(milliseconds: 1_000_000 - Int64(n))
            return Nimbra.MailThread(
                id: Nimbra.MailThread.ID(account: "g1", thread: "t\(n)"), subject: "", sender: nil, snippet: "",
                date: date, messageCount: 1, hasAttachments: says
            )
        }
        func asked(_ ids: Set<String>) -> (FilesAsked) -> Bool {
            { ids.contains($0.thread) }
        }
        // Rows 70 and 110 do not say: the second run (50 to 99), then the third.
        var run = AppModel.nextFilesRun(rows, account: "g1", asked: asked([]))
        #expect(run?.first?.id.thread == "t50")
        #expect(run?.count == 50)
        run = AppModel.nextFilesRun(rows, account: "g1", asked: asked(["t70"]))
        #expect(run?.first?.id.thread == "t100")
        #expect(run?.count == 20)
        #expect(AppModel.nextFilesRun(rows, account: "g1", asked: asked(["t70", "t110"])) == nil)
        // Another account's rows are not this one's.
        #expect(AppModel.nextFilesRun(rows, account: "g2", asked: asked([])) == nil)
    }
}
