import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Swipe Actions as chosen in Settings (`Swipes`), as on the Mac.
struct SwipeChoiceTests {
    private func defaults() -> UserDefaults {
        let name = "swipes-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test func theDefaultsAreTodaysDoneRightSnoozeAndTrashLeft() {
        let swipes = Swipes(defaults: defaults())
        #expect(swipes == .standard)
        #expect(swipes.rightChoices == [.done])
        #expect(swipes.leftChoices == [.snooze, .trash])
        let inbox = { (right: Bool) in swipes.buttons(towardsRight: right, in: .inbox, isUnread: true, isStarred: false) }
        #expect(inbox(true) == [.done])
        #expect(inbox(false) == [.snooze, .trash])
        #expect(Swipes.fullSwipes(inbox(true), towardsRight: true))
        #expect(Swipes.fullSwipes(inbox(false), towardsRight: false))
    }

    @Test func aChoiceIsKeptAndAnUnknownOneReadsAsTheDefault() {
        let defaults = defaults()
        let chosen = Swipes(right: .read, left: .none, leftFull: .star)
        chosen.save(to: defaults)
        #expect(Swipes(defaults: defaults) == chosen)
        // A newer version's action: that place has its default.
        defaults.set("archive", forKey: Swipes.Key.right)
        #expect(Swipes(defaults: defaults).right == .done)
        #expect(Swipes(defaults: defaults).leftFull == .star)
    }

    @Test func noneLeavesItsPlaceOutAndOneActionTwiceIsOneButton() {
        #expect(Swipes(right: .none, left: .snooze, leftFull: .trash).rightChoices.isEmpty)
        #expect(Swipes(right: .done, left: .none, leftFull: .trash).leftChoices == [.trash])
        #expect(Swipes(right: .done, left: .star, leftFull: .star).leftChoices == [.star])
        #expect(Swipes(right: .done, left: .none, leftFull: .none).leftChoices.isEmpty)
        #expect(!Swipes.fullSwipes([], towardsRight: false))
    }

    @Test func readAndStarSayWhatTheyWouldChangeTheThreadTo() {
        let swipes = Swipes(right: .read, left: .read, leftFull: .star)
        #expect(swipes.buttons(towardsRight: true, in: .inbox, isUnread: true, isStarred: false) == [.read])
        #expect(swipes.buttons(towardsRight: true, in: .inbox, isUnread: false, isStarred: false) == [.unread])
        #expect(swipes.buttons(towardsRight: false, in: .sent, isUnread: false, isStarred: true) == [.unread, .unstar])
        #expect(swipes.buttons(towardsRight: false, in: .sent, isUnread: true, isStarred: false) == [.read, .star])
    }

    @Test func eachMailboxHasTheButtonsThatApplyThere() {
        let swipes = Swipes.standard
        func buttons(_ mailbox: Mailbox, right: Bool) -> [SwipeButtonKind] {
            swipes.buttons(towardsRight: right, in: mailbox, isUnread: false, isStarred: false)
        }
        // A split category is an inbox.
        #expect(buttons(.split(category: .promotions), right: true) == [.done])
        #expect(buttons(.split(category: .promotions), right: false) == [.snooze, .trash])
        // Done takes it back to the inbox from Done, Spam and Trash; nowhere else.
        #expect(buttons(.done, right: true) == [.moveToInbox])
        #expect(buttons(.spam, right: true) == [.moveToInbox])
        #expect(buttons(.sent, right: true).isEmpty)
        #expect(buttons(.label(id: "L1"), right: true).isEmpty)
        // Snooze is the inbox's only.
        #expect(buttons(.sent, right: false) == [.trash])
        // In Trash, Trash deletes forever, which asks first: never on a full swipe.
        let trash = buttons(.trash, right: false)
        #expect(trash == [.deleteForever])
        #expect(!Swipes.fullSwipes(trash, towardsRight: false))
        #expect(Swipes.fullSwipes(buttons(.trash, right: true), towardsRight: true))
    }
}

/// Starred first (Settings › Appearance): the Inbox's starred threads above the rest.
struct StarredFirstTests {
    private let calendar = Calendar(identifier: .gregorian)
    private let now = Date(timeIntervalSince1970: 1_765_000_000)

    private func thread(_ id: String, hoursAgo: Double, starred: Bool) -> Nimbra.MailThread {
        MailThread(
            id: Nimbra.MailThread.ID(account: "g1", thread: id), subject: id, sender: nil, snippet: "",
            date: now.addingTimeInterval(-hoursAgo * 3600), messageCount: 1, isStarred: starred
        )
    }

    private var threads: [Nimbra.MailThread] {
        [
            thread("a", hoursAgo: 0.5, starred: false),
            thread("b", hoursAgo: 1, starred: true),
            thread("c", hoursAgo: 72, starred: false),
            thread("d", hoursAgo: 400, starred: true),
        ]
    }

    @Test func starredFirstPutsTheStarredAboveTheRestWithoutGroups() {
        let layout = ThreadGroup.inbox(threads, starredFirst: true, now: now, calendar: calendar)
        #expect(layout.starred?.map(\.id.thread) == ["b", "d"])
        #expect(layout.groups.map(\.id) == ["TODAY", "THIS WEEK"])
        #expect(layout.groups.map { $0.threads.map(\.id.thread) } == [["a"], ["c"]])
    }

    @Test func offOrWithNothingStarredItIsThePlainList() {
        let off = ThreadGroup.inbox(threads, starredFirst: false, now: now, calendar: calendar)
        #expect(off.starred == nil)
        #expect(off.groups.map { $0.threads.map(\.id.thread) } == [["a", "b"], ["c"], ["d"]])
        let none = ThreadGroup.inbox(threads.filter { !$0.isStarred }, starredFirst: true, now: now, calendar: calendar)
        #expect(none.starred == nil)
        #expect(none.groups.map { $0.threads.map(\.id.thread) } == [["a"], ["c"]])
    }

    @Test func everythingStarredLeavesNoGroups() {
        let layout = ThreadGroup.inbox(threads.filter(\.isStarred), starredFirst: true, now: now, calendar: calendar)
        #expect(layout.starred?.count == 2)
        #expect(layout.groups.isEmpty)
    }
}

/// A long conversation's middle folding into one line (`Folding.hidden`), as on the Mac.
struct LongThreadFoldingTests {
    private static let people: [Nimbra.Person] = ["Mira Kovač", "Jonah Reyes", "Ana Petrović", "Noor Haddad", "Luan Gjokaj"].map {
        Nimbra.Person(name: $0, email: "\($0.split(separator: " ")[0].lowercased())@example.com", tone: .violet)
    }

    private func messages(_ count: Int, from: [Int]? = nil) -> [Message] {
        (0..<count).map { index in
            let sender = Self.people[(from?[index] ?? index) % Self.people.count]
            return Message(id: "m\(index)", from: sender, to: [], date: .distantPast, body: "")
        }
    }

    @Test func fiveOrMoreHideAllButTheOldestAndTheLastTwo() {
        #expect(Folding.hidden(messages(4), open: [], revealed: false).isEmpty)
        #expect(Folding.hidden(messages(5), open: [], revealed: false) == 1..<3)
        #expect(Folding.hidden(messages(9), open: [], revealed: false) == 1..<7)
        #expect(Folding.hidden(messages(0), open: [], revealed: false).isEmpty)
        #expect(Folding.hidden(messages(1), open: [], revealed: false).isEmpty)
    }

    @Test func shownOnceTappedAndFromTheOldestOpenOneOn() {
        let nine = messages(9)
        #expect(Folding.hidden(nine, open: [], revealed: true).isEmpty)
        // m4 open (unread, or opened): it and those after it show.
        #expect(Folding.hidden(nine, open: ["m4", "m6"], revealed: false) == 1..<4)
        // Fewer than two left to hide: none are.
        #expect(Folding.hidden(nine, open: ["m2"], revealed: false).isEmpty)
        // The oldest, the one before the latest and the latest never count.
        #expect(Folding.hidden(nine, open: ["m0", "m7", "m8"], revealed: false) == 1..<7)
    }

    @Test func theLineNamesEachSenderOnceOldestFirst() {
        let all = messages(8, from: [0, 1, 0, 1, 2, 3, 4, 0])
        let hidden = all[Folding.hidden(all, open: [], revealed: false)]
        let senders = Folding.senders(hidden)
        #expect(senders.map(\.firstName) == ["Jonah", "Mira", "Ana", "Noor"])
        #expect(Folding.names(senders) == "Jonah, Mira and 2 others")
        #expect(Folding.names(Array(senders.prefix(3))) == "Jonah, Mira and Ana")
        #expect(Folding.names(Array(senders.prefix(2))) == "Jonah and Mira")
        #expect(Folding.names(Array(senders.prefix(1))) == "Jonah")
        let unnamed = Nimbra.Person(name: "", email: "ops@example.com", tone: .sky)
        #expect(Folding.names([unnamed]) == "ops")
    }

    @Test func theSampleHasALongThreadAndAStarredOne() {
        let threads = SampleData.threads()
        let website = threads.first { $0.id.thread == "website" }
        #expect(Folding.hidden(website?.messages ?? [], open: [], revealed: false).count == 4)
        #expect(threads.contains { $0.isStarred })
    }
}

/// The signature edited for one message (`Composer.Signature`), the saved one unchanged.
struct SignatureEditTests {
    private let work = SignatureInfo(id: "s-g", accountId: "g1", name: "Work", html: "<div>G</div><div>+382 69</div>", isDefault: true)

    @Test func anEditIsToldAndResetPutsTheSavedOneBack() {
        var signature = Composer.Signature(work)
        #expect(!signature.isEdited)
        signature.html = "<div>G</div>"
        #expect(signature.isEdited)
        #expect(signature.reset.html == work.html)
        #expect(!signature.reset.isEdited)
        #expect(signature.reset.id == "s-g")
        // A reopened draft's: not known to be edited, nothing to reset to.
        let draft = Composer.Signature(id: nil, html: "<div>X</div>")
        #expect(!draft.isEdited)
        #expect(draft.reset.html == "<div>X</div>")
    }

    @Test func theMessageGoesWithItsOwnSignatureAndSettingsKeepTheirs() async {
        let engine = FakeEngine(accounts: [Fixture.gmail])
        engine.state.withLock { $0.signatures["g1"] = [work] }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        await app.compose()
        let composer = try! #require(app.composer)
        #expect(composer.signature?.isEdited == false)

        app.editSignature(html: "<div>G</div>", for: composer)
        #expect(composer.signature?.isEdited == true)
        #expect(composer.outgoing.html?.contains("+382 69") == false)
        #expect(composer.outgoing.html?.contains("<div>G</div>") == true)
        // Settings' signature is as it was.
        #expect(await app.signatures(for: "g1").first?.html == work.html)

        app.resetSignature(for: composer)
        #expect(composer.signature?.html == work.html)
        #expect(composer.signature?.isEdited == false)
    }

    @Test func changingFromKeepsAnEditedSignature() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap])
        engine.state.withLock {
            $0.signatures["g1"] = [work]
            $0.signatures["i1"] = [SignatureInfo(id: "s-i", accountId: "i1", name: "Home", html: "<div>I</div>", isDefault: true)]
        }
        let app = Fixture.app(engine)
        app.clock = TestClock().clock
        await app.start()
        await app.compose()
        let composer = try! #require(app.composer)
        app.editSignature(html: "<div>Only G</div>", for: composer)

        await app.setFrom("i1", for: composer)
        #expect(composer.signature?.html == "<div>Only G</div>")
        #expect(composer.signature?.isEdited == true)
    }
}
