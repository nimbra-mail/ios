import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Links to an email (`nimbra://message/…`): opened, never acted on, and copied.
@MainActor
struct LinksTests {
    private let link = URL(string: "nimbra://message/a@x.test")!
    private let second = NimbraCore.Account(id: "g2", email: "ana@riangle.com", kind: .gmail, isDefault: false, aliases: [])

    @Test func aLinkOpensItsConversationAndChangesNothing() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail, second])
        engine.state.withLock { state in
            state.linked["<a@x.test>"] = LinkedMessage(accountId: "g2", threadId: "t9")
            state.remote["g2"] = ["t9": Fixture.row("t9")]
        }
        let app = Fixture.app(engine)
        // The tap that starts the app waits for it to be open.
        app.openMessageLink(link)
        #expect(app.openingLink == nil)
        #expect(engine.calls.isEmpty)
        app.isSearching = true
        await app.start()
        await app.openingLink?.value
        let id = MailThread.ID(account: "g2", thread: "t9")
        #expect(app.notifiedThread?.id == id)
        #expect(app.thread(id)?.subject == "Subject t9")
        #expect(app.toast == nil)
        #expect(app.alert == nil)
        #expect(!app.isSearching)
        #expect(app.waitingLink == nil)
        let changes = ["apply", "relabel", "move", "snooze", "send", "queue", "save"]
        #expect(!engine.calls.contains { call in changes.contains { call.hasPrefix($0) } })
    }

    @Test func aLinkNoAccountHasSaysSo() async {
        let app = Fixture.app(FakeEngine(accounts: [Fixture.gmail]))
        await app.start()
        app.openMessageLink(link)
        await app.openingLink?.value
        #expect(app.toast?.text == String(localized: "Nimbra couldn’t find that email in your accounts."))
        #expect(app.notifiedThread == nil)
    }

    @Test func aNewerVersionsLinkIsNotLookedFor() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        app.openMessageLink(try #require(URL(string: "nimbra://archive/a@x.test")))
        await app.openingLink?.value
        #expect(app.toast?.text == String(localized: "Nimbra can’t open that link."))
        #expect(!engine.calls.contains { $0.hasPrefix("findLinked") })
    }

    @Test func offlineIsNotTheSameAsNotFound() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let app = Fixture.app(engine)
        await app.start()
        engine.fail("findLinkedMessage", with: .Offline)
        app.openMessageLink(link)
        await app.openingLink?.value
        #expect(app.alert == .offline)
        #expect(app.toast == nil)
        // No account could be asked, and the engine says only that none has it.
        app.alert = nil
        app.isOffline = false
        app.hasNetwork = false
        app.openMessageLink(link)
        await app.openingLink?.value
        #expect(app.alert == .offline)
        #expect(app.toast == nil)
    }

    @Test func aSecondLinkTakesOver() async throws {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.linked["<a@x.test>"] = LinkedMessage(accountId: "g1", threadId: "t1")
            state.linked["<b@x.test>"] = LinkedMessage(accountId: "g1", threadId: "t2")
            state.remote["g1"] = ["t1": Fixture.row("t1"), "t2": Fixture.row("t2")]
        }
        let app = Fixture.app(engine)
        await app.start()
        app.openMessageLink(link)
        let first = app.openingLink
        app.openMessageLink(try #require(URL(string: "nimbra://message/b@x.test")))
        await first?.value
        await app.openingLink?.value
        #expect(app.notifiedThread?.id.thread == "t2")
    }

    @Test func onlyNimbrasOwnSchemeIsItsLink() throws {
        for own in ["nimbra://message/a", "NIMBRA:anything"] {
            #expect(AppModel.isMessageLink(try #require(URL(string: own))), "\(own)")
        }
        for other in ["https://nimbra.me", "nimbra", "nimbra-sig:a", "nimbra-image:https://x", "mailto:nimbra:a"] {
            #expect(!AppModel.isMessageLink(try #require(URL(string: other))), "\(other)")
        }
    }

    @Test func theLinkCopiedIsTheLatestMessagesThatHasOne() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            let messages = ["<one@x.test>", "<two@x.test>", ""].map(Self.message)
            state.threads["t1"] = NimbraCore.MailThread(id: "t1", messages: messages)
        }
        let app = Fixture.app(engine)
        await app.start()
        let link = await app.messageLink(to: MailThread.ID(account: "g1", thread: "t1"))
        #expect(link == "nimbra://message/%3Ctwo@x.test%3E")
    }

    private static func message(_ messageID: String) -> MailMessage {
        MailMessage(
            key: "", from: NimbraCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: messageID,
            timestampMs: 1_800_000_000_000, snippet: "", blocks: [], text: "Hi", html: nil,
            attachments: [], unsubscribe: nil, authenticity: .unknown, ownCopy: false
        )
    }
}
