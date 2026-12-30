import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What is done to an older conversation of an open group: one only the group's search
/// found, that the list itself has not loaded.
@MainActor
struct SenderGroupOlderTests {
    private static let shop = "news@shop.example.com"
    private nonisolated static let older = Nimbra.MailThread.ID(account: "g1", thread: "o1")
    private nonisolated static let travel = MailLabel(id: "L1", name: "Travel", index: 0, color: nil)
    private static let refusal = NimbraError.Failed(message: "No.")

    /// A list of two conversations from a shop around one from a friend, with the shop's
    /// group open and "o1" and "o2" found in it.
    private func opened(_ mailbox: NimbraCore.Mailbox = .inbox) async -> (AppModel, FakeEngine, SenderGroupRef) {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        let key = ListingKey(account: "g1", mailbox: mailbox)
        let rows = [row("s2", at: 40), Fixture.row("a", at: 30, from: "ben@example.com"), row("s1", at: 20)]
        let found = [row("o1", at: 10), row("o2", at: 5)]
        engine.state.withLock { state in
            state.cached[key] = rows
            state.fresh[key] = ThreadPage(threads: rows, nextPage: "2")
            state.senderPages["g1 first"] = ThreadPage(threads: found, nextPage: nil)
            state.preferences.groupBySender = true
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.show(key)
        let ref = SenderGroupRef(key: key, sender: Self.shop)
        app.openSenderGroup(ref)
        await app.loadOlderMail(ref)
        #expect(members(app, ref) == ["s2", "s1", "o1", "o2"])
        return (app, engine, ref)
    }

    private func row(_ id: String, at seconds: Int64) -> NimbraCore.ThreadRow {
        Fixture.row(id, at: seconds, from: Self.shop)
    }

    private func members(_ app: AppModel, _ ref: SenderGroupRef) -> [String] {
        app.members(of: Self.shop, in: ref.key, previous: []).map(\.id.thread)
    }

    private func undo(_ app: AppModel) async throws {
        await app.run(try #require(app.toast?.action))
    }

    // MARK: Where it is

    @Test func movedFromTheInboxsGroupItLeavesTheInbox() async {
        let (app, engine, ref) = await opened()
        await app.move(Self.older, to: Self.travel)
        #expect(engine.calls.contains("moveToLabel o1 L1 inbox"))
        #expect(members(app, ref) == ["s2", "s1", "o2"])
    }

    /// As the sheet does with what is picked, an older one first.
    @Test func aBulkMoveLedByItLeavesTheInbox() async {
        let (app, engine, ref) = await opened()
        let picked = ["o1", "s1"].map { Nimbra.MailThread.ID(account: "g1", thread: $0) }
        await app.runBulk(.move(Self.travel, leavesInbox: app.source(of: picked[0]).isInboxLike), on: picked)
        #expect(engine.calls.contains("applyMany o1,s1 done"))
        #expect(members(app, ref) == ["s2", "o2"])
    }

    @Test func blockingItsSenderTakesItFromTheInbox() async {
        let (app, engine, _) = await opened()
        await app.blockSender(of: Self.older)
        #expect(engine.calls.contains("block \(Self.shop) o1 inbox"))
    }

    @Test(arguments: [
        (NimbraCore.Mailbox.trash, NimbraCore.MessageBin.trash, "Restored"), (.spam, .spam, "Moved to inbox"),
    ])
    func inABinItIsShownAndRestoredAsWhatIsThere(mailbox: NimbraCore.Mailbox, bin: NimbraCore.MessageBin, says: String) async {
        let (app, engine, ref) = await opened(mailbox)
        #expect(app.outsideInbox(Self.older) == mailbox)
        #expect(app.bin(openedIn: Self.older) == bin)
        #expect(!app.canReportSpam(Self.older))
        let removal = await app.moveToInbox(Self.older)
        #expect(engine.calls.contains("moveToInbox o1 \(mailbox)"))
        #expect(removal?.inverse == (mailbox == .trash ? .trash : .spam))
        #expect(app.toast?.text == says)
        #expect(members(app, ref) == ["s2", "s1", "o2"])
    }

    @Test func aReplyToItMarksItDone() async {
        let (app, engine, ref) = await opened()
        app.preferences.doneAfterAnswer = true
        let composer = Composer(kind: .new, from: "g1")
        composer.answers = Self.older
        await app.doneAfterAnswer(composer)
        #expect(engine.calls.contains("apply o1 done"))
        #expect(members(app, ref) == ["s2", "s1", "o2"])
    }

    @Test func inASharedMailboxsFolderItIsTheSharedMailboxs() async {
        let (app, _, _) = await opened(.label(id: "s-spam"))
        app.sharedFolders["g1"] = SharedFolder.all(in: [
            NimbraCore.Label(id: "s-spam", name: "Junk", shared: SharedPlace(group: "g", name: "support@example.com", role: .spam)),
        ])
        #expect(app.isInSharedMailbox(Self.older))
    }

    // MARK: Given back

    /// An action, the engine's call that is refused, and the mailbox its group is in.
    struct Refused: Sendable, CustomTestStringConvertible {
        let method: String
        var mailbox = NimbraCore.Mailbox.inbox
        let act: @MainActor @Sendable (AppModel) async -> Void
        var testDescription: String { "\(method) \(mailbox)" }
    }

    private nonisolated static let refused: [Refused] = [
        Refused(method: "moveToLabel") { await $0.move(older, to: travel) },
        Refused(method: "relabel") { await $0.toggleLabel(travel, on: older) },
        Refused(method: "relabel", mailbox: .label(id: "L1")) { app in
            app.update(older) { $0.labels = ["Travel"] }
            await app.toggleLabel(travel, on: older)
        },
        Refused(method: "snooze") { await $0.snooze(older, until: .distantFuture) },
        Refused(method: "blockSender") { await $0.blockSender(of: older) },
        Refused(method: "deleteThread", mailbox: .trash) { await $0.deleteForever(older) },
        Refused(method: "moveToInbox", mailbox: .trash) { await $0.moveToInbox(older) },
    ]

    @Test(arguments: refused) func aRefusedActionGivesItBackAsItWas(_ refused: Refused) async throws {
        let (app, engine, ref) = await opened(refused.mailbox)
        let labels = refused.mailbox == .label(id: "L1") ? ["Travel"] : []
        // Meanwhile the search went on.
        app.groupSearches[ref]?.isLoading = true
        engine.fail(refused.method, with: Self.refusal)
        await refused.act(app)
        #expect(engine.state.withLock { $0.failures.isEmpty })
        #expect(members(app, ref) == ["s2", "s1", "o1", "o2"])
        #expect(app.thread(Self.older)?.labels == labels)
        #expect(app.groupSearches[ref]?.isLoading == true)
        #expect(!app.left.contains { $0.id == Self.older })
    }

    @Test func unlabelledItLeavesTheLabelsGroup() async {
        let (app, _, ref) = await opened(.label(id: "L1"))
        app.update(Self.older) { $0.labels = ["Travel"] }
        await app.toggleLabel(Self.travel, on: Self.older)
        #expect(members(app, ref) == ["s2", "s1", "o2"])
    }

    /// What takes it out, with Undo, and the mailbox its group is in.
    struct Undone: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var mailbox = NimbraCore.Mailbox.inbox
        let act: @MainActor @Sendable (AppModel) async -> Void
    }

    private nonisolated static let undone: [Undone] = [
        Undone(testDescription: "done") { await $0.markDoneFromThread(older) },
        Undone(testDescription: "trash") { await $0.trash(older) },
        Undone(testDescription: "spam") { await $0.reportSpam(older) },
        Undone(testDescription: "snooze") { await $0.snooze(older, until: .distantFuture) },
        Undone(testDescription: "restore", mailbox: .trash) { await $0.moveToInbox(older) },
    ]

    @Test(arguments: undone) func undoGivesItBackToItsGroup(_ undone: Undone) async throws {
        let (app, _, ref) = await opened(undone.mailbox)
        await undone.act(app)
        #expect(members(app, ref) == ["s2", "s1", "o2"])
        app.groupSearches[ref]?.isLoading = true
        try await undo(app)
        #expect(members(app, ref) == ["s2", "s1", "o1", "o2"])
        #expect(app.groupSearches[ref]?.isLoading == true)
    }

    /// Its group was closed and forgotten since: nothing is searched for again.
    @Test func undoAfterItsGroupIsForgottenOpensNoSearch() async throws {
        let (app, _, ref) = await opened()
        await app.markDoneFromThread(Self.older)
        app.closeSenderGroup(in: ref.key)
        app.forgetFoundMail(ref.key)
        try await undo(app)
        #expect(app.groupSearches[ref] == nil)
    }

    // MARK: Asked about

    @Test func aRefreshMeanwhileTakesNoneFromWhatWasAskedAbout() async throws {
        let (app, engine, ref) = await opened()
        app.closeSenderGroup(in: ref.key)
        app.askGroup(.done, ref, app.members(of: Self.shop, in: ref.key, previous: []))
        let ask = try #require(app.groupAsk)
        #expect(ask.ids.count == 4)
        await app.refresh(ref.key)
        await app.confirmGroup(ask)
        #expect(engine.calls.contains("applyMany s2,s1,o1,o2 done"))
    }

    @Test func aRefreshMeanwhileTakesNoneFromWhatIsMoved() async throws {
        let (app, engine, ref) = await opened()
        app.closeSenderGroup(in: ref.key)
        app.moveGroup(ref, app.members(of: Self.shop, in: ref.key, previous: []))
        let request = try #require(app.groupLabelling)
        await app.refresh(ref.key)
        // As the sheet does once a label is tapped.
        await app.runBulk(.move(Self.travel, leavesInbox: true), on: request.threads)
        #expect(engine.calls.contains { $0.hasPrefix("relabelMany s2,s1,o1,o2 ") })
    }

    // MARK: Beside the list (wide layouts)

    private func id(_ thread: String) -> Nimbra.MailThread.ID { .init(account: "g1", thread: thread) }

    @Test func inAnOpenGroupTheNeighboursAreTheGroupsOlderOnesToo() async {
        let (app, _, _) = await opened()
        #expect(app.neighbours(of: id("s1"), in: .inbox) == (id("s2"), id("o1")))
        #expect(app.neighbours(of: id("o1"), in: .inbox) == (id("s1"), id("o2")))
        #expect(app.neighbours(of: id("o2"), in: .inbox) == (id("o1"), nil))
        // One that is not the group's keeps the list's.
        #expect(app.neighbours(of: id("a"), in: .inbox) == (nil, nil))
    }

    @Test func inTheGroupedListTheNeighboursHaveARowOfTheirOwn() async throws {
        let (app, engine, ref) = await opened()
        app.closeSenderGroup(in: ref.key)
        let rows = [
            Fixture.row("c", at: 50, from: "eve@example.com"), row("s2", at: 40),
            Fixture.row("a", at: 30, from: "ben@example.com"), row("s1", at: 20),
            Fixture.row("b", at: 10, from: "dan@example.com"),
        ]
        engine.state.withLock { $0.fresh[ref.key] = ThreadPage(threads: rows, nextPage: nil) }
        await app.refresh(ref.key)
        #expect(app.neighbours(of: id("a"), in: .inbox) == (id("c"), id("b")))
        // One in a group goes on from where its group stands.
        #expect(app.neighbours(of: id("s1"), in: .inbox) == (id("c"), id("a")))
        app.preferences.groupBySender = false
        #expect(app.neighbours(of: id("a"), in: .inbox) == (id("s2"), id("s1")))
    }

    @Test func anOlderOneIsShownInItsListUntilItLeaves() async {
        let (app, _, _) = await opened()
        #expect(app.isShown(Self.older, in: .inbox))
        await app.markDone(Self.older)
        #expect(!app.isShown(Self.older, in: .inbox))
    }

    /// Offline, so its messages are not here yet: it stays all the same.
    @Test func anOpenOlderOneStaysWhenItsGroupIsClosedAndForgotten() async {
        let (app, engine, ref) = await opened()
        engine.fail("readThread", with: .Failed(message: "No."), times: 10)
        await app.loadMessages(Self.older)
        app.closeSenderGroup(in: ref.key)
        app.forgetFoundMail(ref.key)
        #expect(app.thread(Self.older) != nil)
    }
}
