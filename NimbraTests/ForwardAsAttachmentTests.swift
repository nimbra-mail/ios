import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Forward as attachment: the More menu's answer that attaches the latest message as it
/// arrived (an `.eml`), as the engine and the sample mail start it. No network.
@MainActor
struct ForwardAsAttachmentTests {
    @Test func itAsksTheEngineForItsOwnKindAndIsComposedAsAForward() {
        #expect(Answer.forwardAsAttachment.kind == .forwardAsAttachment)
        #expect(Answer.forwardAsAttachment.composerKind == .forward)
        // The others are as they were.
        #expect(Answer.forward.kind == .forward)
        #expect(Answer.reply.kind == .reply)
        #expect(Answer.replyAll.kind == .replyAll)
    }

    @Test func theComposerOpensWithTheMessageAttachedAndNothingQuoted() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        let original = AttachmentInfo(
            messageId: "k1", attachmentId: SampleEngine.originalAttachmentId, name: "Q4.eml", mime: "message/rfc822", size: 0
        )
        engine.state.withLock {
            $0.start = DraftStart(
                subject: "Fwd: Q4", to: [], cc: [], bcc: [], quoted: nil, kept: [original], reply: nil,
                signature: nil, from: "ana@gmail.com"
            )
        }
        await app.startAnswer(.forwardAsAttachment, to: MailThread.ID(account: "g1", thread: "t1"))
        let composer = try #require(app.composer)
        #expect(engine.calls.contains("startAnswer t1 forwardAsAttachment"))
        #expect(composer.kind == .forward)
        #expect(composer.subject == "Fwd: Q4")
        #expect(composer.kept == [original])
        #expect(composer.quoted == nil)
        #expect(composer.reply == nil)
        // Its size is not known until it is downloaded.
        #expect(composer.attachmentBytes == 0)
    }

    // MARK: Sample mail

    @Test func theSampleEngineAttachesTheLatestMessageAsTheEngineDoes() throws {
        let engine = SampleEngine()
        let thread = try engine.readThread(accountId: SampleData.work.id, threadId: "launch")
        let latest = try #require(thread.messages.last)
        let start = try engine.startAnswer(accountId: SampleData.work.id, threadId: "launch", kind: .forwardAsAttachment, dateText: "")
        #expect(start.subject == "Fwd: Q4 launch plan, final review")
        #expect(start.to.isEmpty && start.cc.isEmpty && start.bcc.isEmpty)
        #expect(start.quoted == nil)
        #expect(start.reply == nil)
        // One file, the message itself: its own PDF is inside it.
        #expect(start.kept == [
            AttachmentInfo(
                messageId: latest.key, attachmentId: "nimbra-original", name: "Q4 launch plan, final review.eml",
                mime: "message/rfc822", size: 0
            ),
        ])
    }

    @Test func theSampleEnginesForwardStillQuotesAndKeepsTheFiles() throws {
        let engine = SampleEngine()
        let start = try engine.startAnswer(accountId: SampleData.work.id, threadId: "launch", kind: .forward, dateText: "")
        #expect(start.quoted != nil)
        #expect(start.kept.map(\.name) == ["Q4-Launch-Plan.pdf"])
        #expect(start.reply == nil)
    }

    @Test func theSampleMessagesHaveAKey() throws {
        let engine = SampleEngine()
        let thread = try engine.readThread(accountId: SampleData.work.id, threadId: "launch")
        #expect(!thread.messages.isEmpty)
        #expect(thread.messages.allSatisfy { !$0.key.isEmpty && $0.key == $0.messageId })
    }

    @Test func theSampleOriginalDownloadsAsAMessage() throws {
        let engine = SampleEngine()
        let start = try engine.startAnswer(accountId: SampleData.work.id, threadId: "launch", kind: .forwardAsAttachment, dateText: "")
        let original = try #require(start.kept.first)
        let data = try engine.downloadAttachment(
            accountId: SampleData.work.id, messageId: original.messageId, attachmentId: original.attachmentId
        )
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.hasPrefix("From: "))
        #expect(text.contains("\r\nSubject: Q4 launch plan, final review\r\n"))
        #expect(text.contains("Final deck is attached"))
        // An unknown message is not made up.
        #expect(throws: NimbraError.self) {
            try engine.downloadAttachment(accountId: SampleData.work.id, messageId: "nope", attachmentId: "nimbra-original")
        }
    }
}
