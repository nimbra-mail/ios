import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Inbox categories: nothing changes until the person chooses, each account has its own, and
/// what is said of Gmail is only what is known.
@MainActor
struct CategoriesTests {
    // MARK: Before anything is chosen

    @Test func nothingChangesUntilAStyleIsChosen() async {
        let (app, engine) = await started()
        #expect(app.splits("g1") == [.primary, .updates, .promotions])
        #expect(app.splits("i1").isEmpty)
        #expect(names(app, "g1") == ["Primary", "Updates", "Promotions"])
        #expect(!app.sortsSender(id("g1", "t1")))
        #expect(!engine.calls.contains { call in
            ["setCategoryStyle", "setSortOnGmail", "setImportantOnly", "choose"].contains { call.hasPrefix($0) }
        })
    }

    // MARK: A style

    @Test func aStyleIsThatAccountsAlone() async {
        let (app, _) = await started()
        await app.setCategoryStyle(.importantOther, for: "i1")
        #expect(app.splits("i1") == [.important, .other])
        #expect(app.splits("g1") == [.primary, .updates, .promotions])
        #expect(names(app, "i1") == ["Important", "Other"])
        // Gmail's keep Gmail's names: nothing was chosen for it.
        #expect(names(app, "g1") == ["Primary", "Updates", "Promotions"])
    }

    @Test func aStyleChosenOnGmailTakesNimbrasNamesAndIsRemembered() async {
        let (app, _) = await started()
        await app.setCategoryStyle(.importantOther, for: "g1")
        await app.setCategoryStyle(.categories, for: "g1")
        #expect(names(app, "g1") == ["People", "Notifications", "Newsletters"])
        #expect(app.categoryStore.chosen == ["g1"])
        app.forgetCategories("g1")
        #expect(app.categoryStore.chosen.isEmpty)
    }

    @Test func offIsOneListAndTheCategoryShownGivesWay() async {
        let (app, _) = await started()
        app.split = .updates
        #expect(app.shownSplit == .updates)
        await app.setCategoryStyle(.off, for: "g1")
        #expect(app.splits("g1").isEmpty)
        #expect(app.shownSplit == nil)
        #expect(app.inboxMailbox == .inbox)
    }

    @Test func aStyleThatCouldNotBeSetIsNotShown() async {
        let (app, engine) = await started()
        engine.fail("setCategoryStyle", with: .Failed(message: "no"), times: 5)
        await app.setCategoryStyle(.off, for: "g1")
        #expect(app.splits("g1").count == 3)
        #expect(app.categoryStore.chosen.isEmpty)
    }

    @Test func aCategorysCountIsItsLabelsTogether() async {
        let (app, engine) = await started()
        engine.state.withLock { state in
            state.counts["g1"] = [
                LabelCount(labelId: "CATEGORY_UPDATES", unread: 2, total: 2), LabelCount(labelId: "CATEGORY_FORUMS", unread: 1, total: 1),
                LabelCount(labelId: "CATEGORY_SOCIAL", unread: 4, total: 4),
            ]
        }
        await app.refreshInbox()
        #expect(app.count(SplitCategory.updates.mailbox, in: "g1") == 7)
    }

    // MARK: Sort on Gmail

    @Test func aStyleNeverTurnsOnSortingInGmail() async {
        let (app, engine) = await started()
        for style in [CategoryStyle.off, .importantOther, .categories] { await app.setCategoryStyle(style, for: "g1") }
        #expect(!engine.calls.contains { $0.hasPrefix("setSortOnGmail") })
        #expect(app.categories["g1"]?.sortOnGmail == false)
        await app.setSortsOnGmail(true, for: "g1")
        #expect(app.categories["g1"]?.sortOnGmail == true)
        // No other account has it.
        await app.setSortsOnGmail(true, for: "i1")
        #expect(!engine.calls.contains { $0.hasPrefix("setSortOnGmail i1") })
    }

    @Test func whatIsSaidOfGmailIsOnlyWhatIsKnown() {
        let ana = SenderSorting(account: "g1", name: "Ana", address: "ana@example.com", chosen: nil, choices: [.people, .newsletters], style: .categories)
        // Gmail's answer is not known: it is asked, never "moved".
        #expect(AppModel.sorted(ana, in: .newsletters, onGmail: true) == "Nimbra will ask Gmail to keep mail from Ana in Newsletters.")
        #expect(AppModel.sorted(ana, in: .newsletters, onGmail: false) == "Mail from Ana now goes to Newsletters.")
        #expect(AppModel.sorted(ana, in: nil, onGmail: true) == "Nimbra sorts mail from Ana by itself again.")
    }

    // MARK: Always show in…

    @Test func alwaysShowInIsOnlyWhereNimbraSorts() async {
        let (app, engine) = await started { $0.categories["i1"] = Self.sorted }
        #expect(app.sortsSender(id("i1", "t2")))
        #expect(!app.sortsSender(id("g1", "t1")))
        let sender = await app.senderSorting(id("i1", "t2"))
        #expect(sender?.address == "ben@example.com")
        #expect(sender?.chosen == nil)
        #expect(sender?.choices == [.people, .forums, .newsletters])
        guard let sender else { return }
        await app.alwaysShow(sender, in: .newsletters)
        #expect(engine.calls.contains("choose ben@example.com newsletters"))
        #expect(await app.senderSorting(id("i1", "t2"))?.chosen == .newsletters)
        await app.alwaysShow(sender, in: nil)
        #expect(engine.calls.contains("choose ben@example.com automatic"))
    }

    @Test func aChoiceThatCannotBeReadIsNotShownAsAutomatic() async {
        let (app, engine) = await started { $0.categories["i1"] = Self.sorted }
        engine.fail("senderCategory", with: .Failed(message: "no"), times: 5)
        #expect(await app.senderSorting(id("i1", "t2")) == nil)
    }

    @Test func aChoiceThatFailedSaysNothingWasDone() async throws {
        let (app, engine) = await started { $0.categories["i1"] = Self.sorted }
        let sender = try #require(await app.senderSorting(id("i1", "t2")))
        engine.fail("chooseSenderCategory", with: .Failed(message: "no"), times: 5)
        app.toast = nil
        await app.alwaysShow(sender, in: .people)
        #expect(app.toast == nil)
    }

    // MARK: Only important mail

    @Test func importantOnlyCountsOnlyWhileTheInboxIsDivided() async {
        let (app, _) = await started { $0.categories["o1"] = FakeEngine.categories(.importantOther) }
        #expect(!app.pushTellsTooMuch("o1"))
        await app.setImportantOnly(true, for: "o1")
        #expect(app.notifiesImportantOnly("o1"))
        // Its push is filled in by the extension, which cannot tell: the app's own check tells.
        #expect(app.pushTellsTooMuch("o1"))
        await app.setCategoryStyle(.off, for: "o1")
        #expect(!app.notifiesImportantOnly("o1"))
        #expect(!app.pushTellsTooMuch("o1"))
        // Gmail's push only wakes the app, and the engine leaves the rest out.
        await app.setImportantOnly(true, for: "g1")
        #expect(app.notifiesImportantOnly("g1"))
        #expect(!app.pushTellsTooMuch("g1"))
    }

    // MARK: Fixtures

    private static let sorted = FakeEngine.categories(.categories, choices: [.people, .forums, .newsletters])

    private func started(_ setUp: (inout FakeEngine.State) -> Void = { _ in }) async -> (AppModel, FakeEngine) {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.imap, Fixture.microsoft])
        engine.state.withLock { state in
            state.cached[ListingKey(account: "g1", mailbox: .inbox)] = [Fixture.row("t1", from: "ben@example.com")]
            state.cached[ListingKey(account: "i1", mailbox: .inbox)] = [Fixture.row("t2", from: "ben@example.com")]
            setUp(&state)
        }
        let app = Fixture.app(engine)
        await app.start()
        await app.refresh(ListingKey(account: "i1", mailbox: .inbox))
        return (app, engine)
    }

    private func id(_ account: String, _ thread: String) -> Nimbra.MailThread.ID {
        Nimbra.MailThread.ID(account: account, thread: thread)
    }

    private func names(_ app: AppModel, _ account: String) -> [String] {
        app.splits(account).map { String(localized: app.title(of: $0, in: account)) }
    }
}
