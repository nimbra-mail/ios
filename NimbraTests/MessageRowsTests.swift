import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// One row per message (Group messages into conversations, off), and every account's list
/// brought up to date over what the device keeps. An action on a message's row is that
/// message's alone; only Snooze and Remind me are its conversation's.
@MainActor
struct MessageRowsTests {
    private static let inbox = ListingKey(account: "g1", mailbox: .inbox)
    private static let old = "m:t1:1"
    private static let new = "m:t1:2"
    private let older = Nimbra.MailThread.ID(account: "g1", thread: old)
    private let newer = Nimbra.MailThread.ID(account: "g1", thread: new)

    // MARK: The list

    @Test func offTheInboxListsMessagesAndNothingElseIsAskedForThem() async {
        let (app, engine) = await started()
        #expect(rows(app) == [Self.new, Self.old, "m:t9:1"])
        #expect(engine.calls.contains("messages g1 \(Mailbox.inbox) first 30"))
        #expect(app.listings[Self.inbox]?.isUnavailable == false)
    }

    @Test func groupedNothingAsksForMessages() async {
        let (app, engine) = await started(conversations: true)
        #expect(rows(app) == ["t1"])
        #expect(!engine.calls.contains { $0.hasPrefix("messages") || $0.hasPrefix("readMessage") })
    }

    @Test func theSettingListsAgainTheOtherWay() async {
        let (app, _) = await started(conversations: true)
        await app.setPreference(\.conversations, false)
        #expect(rows(app) == [Self.new, Self.old, "m:t9:1"])
        await app.setPreference(\.conversations, true)
        #expect(rows(app) == ["t1"])
    }

    @Test func offlineAnOpenListKeepsItsRowsAndOneNeverFetchedSaysSo() async {
        let (app, engine) = await started()
        engine.fail("messagesPage", with: .Offline, times: 50)
        await app.refreshInbox()
        #expect(rows(app).count == 3)
        #expect(app.listings[Self.inbox]?.isUnavailable == false)
        let sent = ListingKey(account: "g1", mailbox: .sent)
        await app.refreshListing(sent)
        #expect(app.listings[sent]?.isUnavailable == true)
        // Back online, the same list comes.
        engine.state.withLock { state in
            state.failures = [:]
            state.messagePages[sent] = ThreadPage(threads: [Fixture.row("m:t5:1")], nextPage: nil)
        }
        await app.refreshListing(sent)
        #expect(app.listings[sent]?.isUnavailable == false)
        #expect(app.listings[sent]?.threads.count == 1)
    }

    @Test func snoozedRemindersAndDraftsStayConversations() async {
        let (app, _) = await started()
        #expect(!app.listsMessages(.snoozed))
        #expect(!app.listsMessages(.reminders))
        #expect(!app.listsMessages(.drafts))
        #expect(app.listsMessages(.inbox) && app.listsMessages(.sent) && app.listsMessages(.label(id: "L1")))
    }

    // MARK: Answers

    @Test(arguments: [Answer.reply, .replyAll, .forward])
    func answeringAnOlderMessagesRowAnswersThatMessage(_ answer: Answer) async {
        let (app, engine) = await started()
        await app.startAnswer(answer, to: older)
        #expect(engine.calls.contains("startAnswer \(Self.old) \(answer.kind)"))
        #expect(engine.calls.contains("readMessage \(Self.old)"))
        // Never its conversation, nor the newer message of it.
        #expect(!engine.calls.contains { $0.hasPrefix("startAnswer t1") || $0.hasPrefix("startAnswer \(Self.new)") })
        #expect(!engine.calls.contains { $0.hasPrefix("read t1") || $0 == "readMessage \(Self.new)" })
        #expect(app.composer?.subject == "Re: Lunch")
    }

    @Test func anAnswerKeepsTheProtectionOfTheMessageItAnswers() async {
        let (app, _) = await started()
        // The older one came encrypted, the newer one did not.
        await app.startAnswer(.reply, to: older)
        #expect(app.composer?.protection?.encrypt == true)
        if let composer = app.composer { app.discard(composer) }
        await app.startAnswer(.reply, to: newer)
        #expect(app.composer != nil)
        #expect(app.composer?.protection?.encrypt != true)
    }

    @Test(arguments: [NimbraError.NotFound, .Offline])
    func anAnswerDoesNotStartWhenTheMessageCannotBeRead(_ error: NimbraError) async {
        let (app, engine) = await started()
        engine.fail("readMessage", with: error, times: 50)
        await app.startAnswer(.reply, to: older)
        #expect(app.composer == nil)
    }

    @Test func anAnswerDoesNotStartOnAnEmptyMessage() async {
        let (app, engine) = await started()
        engine.state.withLock { $0.threads[Self.old] = NimbraCore.MailThread(id: Self.old, messages: []) }
        await app.startAnswer(.reply, to: older)
        #expect(app.composer == nil)
    }

    // MARK: Actions

    @Test func doneIsThatMessagesAlone() async {
        let (app, engine) = await started()
        await app.markDone(older)
        #expect(changed(engine) == ["apply \(Self.old) \(ThreadAction.done)"])
        #expect(rows(app) == [Self.new, "m:t9:1"])
    }

    @Test func trashIsThatMessagesAlone() async {
        let (app, engine) = await started()
        await app.trash(older)
        #expect(changed(engine) == ["apply \(Self.old) \(ThreadAction.trash)"])
        #expect(rows(app) == [Self.new, "m:t9:1"])
    }

    @Test func readIsThatMessagesAlone() async {
        let (app, engine) = await started()
        await app.markRead(newer)
        #expect(changed(engine) == ["apply \(Self.new) \(ThreadAction.markRead)"])
        #expect(app.thread(newer)?.isUnread == false)
        #expect(app.thread(older)?.isUnread == true)
    }

    @Test func movingAndLabellingAreThatMessagesAlone() async {
        let (app, engine) = await started()
        let travel = MailLabel(id: "L1", name: "Travel", index: 0)
        await app.toggleLabel(travel, on: newer)
        #expect(app.thread(newer)?.labels.contains("Travel") == true)
        #expect(app.thread(older)?.labels.contains("Travel") != true)
        await app.move(older, to: travel)
        #expect(rows(app) == [Self.new, "m:t9:1"])
        #expect(changed(engine) == [
            "relabel \(Self.new) +[\"L1\"] -[]", "moveToLabel \(Self.old) L1 \(Mailbox.inbox)",
        ])
    }

    @Test func deletingForeverIsThatMessagesAlone() async {
        let (app, engine) = await started()
        _ = await app.deleteForever(older)
        #expect(changed(engine) == ["deleteThread g1 \(Self.old)"])
    }

    @Test func actingOnASelectionTakesThePickedMessagesOnly() async {
        let (app, engine) = await started()
        await app.runBulk(.apply(.done), on: [older])
        let asked = changed(engine)
        #expect(asked.count == 1)
        #expect(asked.first?.contains(Self.old) == true)
        #expect(asked.first?.contains(Self.new) == false)
        #expect(rows(app) == [Self.new, "m:t9:1"])
    }

    @Test(arguments: [false, true])
    func snoozeAndRemindTakeTheWholeConversation(_ onlyIfNoReply: Bool) async {
        let (app, engine) = await started()
        // The engine puts the conversation away: neither of its messages is listed any more.
        engine.state.withLock { $0.messagePages[Self.inbox] = ThreadPage(threads: [Fixture.row("m:t9:1", at: 1_700_000_000)], nextPage: nil) }
        await app.snooze(older, until: Date(milliseconds: 1_900_000_000_000), onlyIfNoReply: onlyIfNoReply)
        #expect(engine.calls.contains("snooze \(Self.old) \(onlyIfNoReply)"))
        #expect(rows(app) == ["m:t9:1"])
    }

    // MARK: Reading

    @Test func openingARowReadsThatMessage() async {
        let (app, engine) = await started()
        await app.open(older)
        #expect(engine.calls.contains("readMessage \(Self.old)"))
        #expect(!engine.calls.contains { $0.hasPrefix("read t1") })
        #expect(app.thread(older)?.messages.count == 1)
    }

    @Test func aLinkStillOpensItsConversation() async throws {
        let (app, engine) = await started()
        engine.state.withLock { state in
            state.linked["<a@x.test>"] = LinkedMessage(accountId: "g1", threadId: "t1")
            state.remote["g1"] = ["t1": Fixture.row("t1")]
        }
        app.openMessageLink(try #require(URL(string: "nimbra://message/a@x.test")))
        await app.openingLink?.value
        #expect(app.notifiedThread?.id == Nimbra.MailThread.ID(account: "g1", thread: "t1"))
    }

    @Test func theLinkCopiedFromARowIsThatMessages() async {
        let (app, _) = await started()
        #expect(await app.messageLink(to: older) == "nimbra://message/%3Cold@x.test%3E")
    }

    // MARK: Rows kept under fresh ones

    @Test func aRefreshKeepsWhatWasScrolledToAndDropsWhatItCannotPlace() {
        let listed = [thread("c", 3), thread("b", 2), thread("a", 1)]
        // They meet at b: a stays under them.
        #expect(AppModel.olderThan([thread("d", 4), thread("c", 3), thread("b", 2)], listed: listed, whole: false).map(\.id.thread) == ["a"])
        // They do not meet: what came between is not known.
        #expect(AppModel.olderThan([thread("z", 9)], listed: listed, whole: false).isEmpty)
        // All of it came.
        #expect(AppModel.olderThan([thread("c", 3)], listed: listed, whole: true).isEmpty)
        #expect(AppModel.messagesAsked(listed: 0) == 30)
        #expect(AppModel.messagesAsked(listed: 31) == 60)
        #expect(AppModel.messagesAsked(listed: 5_000) == 100)
    }

    @Test func freshRowsGoOverKeptOnesEachOnce() {
        let kept = [thread("b", 2, "g1"), thread("a", 1, "g1"), thread("y", 2, "i1"), thread("x", 1, "i1")]
        // g1 answered a full page that meets its kept rows; i1 could not be reached.
        let merged = AppModel.everyUpToDate(
            [thread("c", 3, "g1"), thread("b", 2, "g1")], over: kept, answered: ["g1"], failed: true, perAccount: 2
        )
        #expect(Set(merged.map(\.id.thread)) == ["c", "b", "a", "y", "x"])
        #expect(merged.count == 5)
        #expect(merged.first?.id.thread == "c")
        #expect(merged.map(\.date) == merged.map(\.date).sorted(by: >))
    }

    @Test func theSameIdInTwoAccountsIsTwoRows() {
        let merged = AppModel.everyUpToDate(
            [thread("a", 1, "g1")], over: [thread("a", 1, "i1")], answered: ["g1"], failed: true, perAccount: 30
        )
        #expect(Set(merged.map(\.id.account)) == ["g1", "i1"])
    }

    @Test func whatLeftAnAccountThatAnsweredAllOfItLeaves() {
        let merged = AppModel.everyUpToDate(
            [thread("b", 2, "g1")], over: [thread("b", 2, "g1"), thread("a", 1, "g1")], answered: ["g1"], failed: false, perAccount: 30
        )
        #expect(merged.map(\.id.thread) == ["b"])
        // An account with nothing left in it, which answered.
        #expect(AppModel.everyUpToDate([], over: [thread("a", 1, "g1")], answered: ["g1"], failed: false, perAccount: 30).isEmpty)
    }

    @Test func theNextPageOfEveryAccountAsksPastWhatIsListed() {
        let listed = (0..<75).map { thread("\($0)", TimeInterval($0), "g1") } + [thread("x", 1, "i1")]
        #expect(AppModel.nextPerAccount(listed, now: 30) == 120)
        #expect(AppModel.nextPerAccount([], now: 30) == 60)
        #expect(AppModel.nextPerAccount([], now: 480) == 480)
    }

    @Test func anAccountThatCannotBeReachedKeepsItsRowsInAllInboxes() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { $0.allInboxes = [Self.row("b", 1_800_000_000, "g1"), Self.row("a", 1_700_000_000, "i1")] }
        let app = Fixture.app(engine)
        await app.start()
        await app.showAllInboxes()
        engine.state.withLock { $0.unreached = ["i1"] }
        await app.refreshAll()
        #expect(app.allInboxesListing?.threads.map(\.id.thread) == ["b", "a"])
    }

    /// The next page lands in the list it is added to: read while it was being changed, it
    /// stopped the app ("Fatal access conflict detected").
    @Test func theNextPageOfMessagesInAllInboxesIsAddedToTheList() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock { state in
            state.preferences.conversations = false
            state.messagePages[Self.inbox] = ThreadPage(threads: [Fixture.row("m:t3:1", at: 1_800_000_000)], nextPage: "g1-2")
            state.messagePages[ListingKey(account: "i1", mailbox: .inbox)] = ThreadPage(
                threads: [Fixture.row("m:t2:1", at: 1_700_000_000)], nextPage: nil
            )
            state.nextMessages["g1-2"] = ThreadPage(threads: [Fixture.row("m:t1:1", at: 1_750_000_000)], nextPage: nil)
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.showAllInboxes()
        await app.loadMoreAllInboxes()
        #expect(app.allInboxesListing?.threads.map(\.id.thread) == ["m:t3:1", "m:t1:1", "m:t2:1"])
        #expect(app.allInboxesListing?.nextPage == nil)
    }

    // MARK: The demo

    @Test func theDemoAnswersTheMessageOfTheRow() throws {
        let engine = SampleEngine()
        let account = try #require(engine.accounts().first { $0.kind == .gmail }).id
        let rows = try engine.messagesPage(accountId: account, mailbox: .inbox, page: nil, limit: 100).threads
        let conversation = try #require(try engine.cachedThreads(accountId: account, mailbox: .inbox).first { $0.messageCount > 1 })
        let first = "m:\(conversation.id):0"
        #expect(rows.contains { $0.id == first })
        let start = try engine.startAnswer(accountId: account, threadId: first, kind: .reply, dateText: "Monday")
        let read = try engine.readThread(accountId: account, threadId: conversation.id)
        #expect(start.reply?.messageId == read.messages.first?.messageId)
        _ = try engine.apply(accountId: account, threadId: first, action: .trash)
        let after = try engine.messagesPage(accountId: account, mailbox: .inbox, page: nil, limit: 100).threads
        #expect(after.count == rows.count - 1)
        #expect(!after.contains { $0.id == first })
    }

    // MARK: Fixtures

    private func started(conversations: Bool = false) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { state in
            state.preferences.conversations = conversations
            state.markReadAfterMs = nil
            state.securities["g1"] = SecurityFixture.openpgp()
            state.cached[Self.inbox] = [Fixture.row("t1", unread: true)]
            state.messagePages[Self.inbox] = ThreadPage(threads: [
                Fixture.row(Self.new, unread: true, at: 1_800_000_000),
                Fixture.row(Self.old, unread: true, at: 1_799_000_000),
                Fixture.row("m:t9:1", at: 1_700_000_000),
            ], nextPage: nil)
            let sealed = SecurityFixture.message("<old@x.test>", security: SecurityFixture.security(nil, .decrypted))
            state.threads[Self.old] = NimbraCore.MailThread(id: Self.old, messages: [sealed])
            state.threads[Self.new] = NimbraCore.MailThread(id: Self.new, messages: [SecurityFixture.message("<new@x.test>")])
            state.start = DraftStart(
                subject: "Re: Lunch", to: ["ana@example.com"], cc: [], bcc: [], quoted: nil, kept: [], reply: nil, signature: nil, from: "ana@gmail.com"
            )
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.refreshInbox()
        return (app, engine)
    }

    private func rows(_ app: AppModel) -> [String] {
        (app.listings[Self.inbox]?.threads ?? []).map(\.id.thread)
    }

    /// The calls that change mail.
    private func changed(_ engine: FakeEngine) -> [String] {
        engine.calls.filter { call in
            ["apply", "relabel", "moveToLabel", "moveToInbox", "deleteThread"].contains { call.hasPrefix($0) }
        }
    }

    private static func row(_ id: String, _ seconds: Int64, _ account: String) -> NimbraCore.ThreadRow {
        var row = Fixture.row(id, at: seconds)
        row.accountId = account
        return row
    }

    private func thread(_ id: String, _ seconds: TimeInterval, _ account: String = "g1") -> Nimbra.MailThread {
        Nimbra.MailThread(row: Fixture.row(id, at: Int64(seconds)), account: account, labelNames: [:])
    }
}
