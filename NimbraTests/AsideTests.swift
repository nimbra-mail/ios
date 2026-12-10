import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// A conversation shows only the messages in the mailbox it is open in, as Gmail does:
/// the rest are set aside behind a line ("1 deleted message").
@MainActor
struct AsideTests {
    private static func message(_ id: String, at seconds: Int64, bin: MessageBin?) -> MailMessage {
        MailMessage(
            key: "", from: NimbraCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: "<\(id)@example.com>",
            timestampMs: 1_800_000_000_000 + seconds * 1000, snippet: id, blocks: [], text: id, html: nil,
            attachments: [], unsubscribe: nil, authenticity: .unknown, ownCopy: false, bin: bin
        )
    }

    /// An old message deleted, then a reply in the inbox.
    private static let conversation = NimbraCore.MailThread(
        id: "t1", messages: [message("old", at: 0, bin: .trash), message("reply", at: 60, bin: nil)]
    )

    private func opened(listedIn mailbox: Mailbox) async -> Nimbra.MailThread? {
        let engine = FakeEngine(accounts: [Fixture.imap])
        engine.state.withLock { $0.threads["t1"] = Self.conversation }
        let app = Fixture.app(engine)
        await app.start()
        app.listings[ListingKey(account: "i1", mailbox: mailbox)] = Listing(
            threads: [Nimbra.MailThread(row: Fixture.row("t1"), account: "i1")]
        )
        let id = Nimbra.MailThread.ID(account: "i1", thread: "t1")
        await app.loadMessages(id)
        return app.opened[id]
    }

    @Test func theInboxSetsTheDeletedMessageAside() async throws {
        let thread = try #require(await opened(listedIn: .inbox))
        #expect(thread.messages.map { $0.id } == ["<reply@example.com>"])
        #expect(thread.aside.map { $0.id } == ["<old@example.com>"])
        #expect(thread.messageCount == 1)
        // Shown on asking, in date order.
        #expect(thread.withAside.messages.map { $0.id } == ["<old@example.com>", "<reply@example.com>"])
    }

    @Test func trashShowsOnlyWhatIsInTrash() async throws {
        let thread = try #require(await opened(listedIn: .trash))
        #expect(thread.messages.map { $0.id } == ["<old@example.com>"])
        #expect(thread.aside.map { $0.id } == ["<reply@example.com>"])
    }

    @Test func messagesThatDoNotSayWhereTheyAreAllShow() {
        var thread = Nimbra.MailThread(id: .init(account: "i1", thread: "t"), subject: "", sender: nil, snippet: "", date: .now, messageCount: 2)
        thread.arrange([Message(Self.message("a", at: 0, bin: nil)), Message(Self.message("b", at: 1, bin: nil))], in: .trash)
        #expect(thread.messages.count == 2)
        #expect(thread.aside.isEmpty)
    }

    @Test func theLineSaysWhatIsSetAside() {
        let trashed = Message(Self.message("a", at: 0, bin: .trash))
        let spam = Message(Self.message("b", at: 1, bin: .spam))
        let kept = Message(Self.message("c", at: 2, bin: nil))
        #expect(ThreadView.asideText([trashed], openIn: nil) == "1 deleted message")
        #expect(ThreadView.asideText([spam, spam], openIn: nil) == "2 messages in Spam")
        #expect(ThreadView.asideText([trashed, spam], openIn: nil) == "2 messages in Trash or Spam")
        #expect(ThreadView.asideText([kept], openIn: .trash) == "1 message not in Trash")
        #expect(ThreadView.asideText([kept, kept], openIn: .spam) == "2 messages not in Spam")
    }
}
