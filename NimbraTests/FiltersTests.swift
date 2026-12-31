import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Mail filters in the app: made, changed, deleted and taken back, counted, done to the mail
/// already there, run over what arrived while Nimbra was closed, and what push and a backup
/// have to know of them. No network, no Keychain.
@MainActor
struct FiltersTests {
    private static let kept = [
        MailFilter(id: "f1", query: "from:ana", archive: true), MailFilter(id: "f2", query: "from:ben", star: true), MailFilter(id: "f3", query: "tea", markRead: true),
    ]

    private func started(_ engine: FakeEngine, clock: TestClock = TestClock()) async -> AppModel {
        let app = Fixture.app(engine)
        app.clock = clock.clock
        await app.start()
        await app.loadAllFilters()
        return app
    }

    private func engine(_ accounts: [NimbraCore.Account] = [Fixture.gmail, Fixture.imap]) -> FakeEngine {
        let engine = FakeEngine(accounts: accounts)
        engine.state.withLock { $0.filters["g1"] = Self.kept }
        return engine
    }

    private func form(_ app: AppModel, _ query: String = "from:cleo", in account: String = "g1") throws -> FilterForm {
        let form = try #require(app.filterForm(nil, in: account))
        form.match = FilterMatch(query: query)
        form.marksRead = true
        return form
    }

    // MARK: Forms

    @Test func aNewFilterStartsOnAnEmptyFrom() async throws {
        let app = await started(engine())
        let form = try #require(app.filterForm(nil, in: "g1"))
        #expect(form.match.lines.map(\.kind) == [.from])
        #expect(form.query.isEmpty)
        // Not another empty From; each other kind, and From again once this one has a value.
        #expect(form.addable == [.to, .subject, .words, .without, .attachment])
        form.match.lines[0].typed = "ana"
        form.add(.without)
        form.add(.attachment)
        #expect(form.addable == [.from, .to, .subject, .words])
    }

    @Test func aFilterMadeFromAMailLooksForItsSenderAndNotTheUser() async throws {
        let app = await started(engine())
        let id = MailThread.ID(account: "g1", thread: "t")
        let (me, ben) = (Person(name: "Ana", email: "ANA@gmail.com"), Person(name: "Ben", email: "ben@example.com"))
        app.opened[id] = MailThread(id: id, subject: "Re: Your order", messages: [
            Message(from: ben, to: [me], date: .now, body: "x"), Message(from: me, to: [ben], date: .now, body: "y"),
        ])
        let form = try #require(app.filterForm(like: id))
        #expect(form.query == "from:ben@example.com")
        #expect(form.match.lines.map(\.kind) == [.from, .subject])
        #expect(form.subject.words == ["Your", "order"])
        form.toggleDomain(in: form.match.lines[0].id)
        form.tapWord(1, in: form.match.lines[1].id)
        #expect(form.query == "from:@example.com subject:order")
        #expect(form.hasDomain(form.match.lines[0]))
        #expect(form.domain == "example.com")
        form.toggleDomain(in: form.match.lines[0].id)
        #expect(form.match.lines[0].values == ["ben@example.com"])

        // Without a subject, no line for it; from the user alone, no filter to make.
        app.opened[id]?.subject = "(no subject)"
        #expect(app.filterForm(like: id)?.match.lines.map(\.kind) == [.from])
        app.opened[id]?.messages.removeFirst()
        #expect(app.filterForm(like: id) == nil)
    }

    @Test func mailInASharedMailboxOffersNoFilter() async {
        let app = await started(engine([Fixture.microsoft]))
        app.sharedFolders["o1"] = SharedFolder.all(in: [
            NimbraCore.Label(id: "s-inbox", name: "Inbox", shared: SharedPlace(group: "g", name: "support@example.com", role: .inbox)),
        ])
        let thread = Nimbra.MailThread(row: Fixture.row("t1", from: "ben@example.com"), account: "o1")
        app.listings = [ListingKey(account: "o1", mailbox: .inbox): Listing(threads: [thread])]
        #expect(app.filterForm(like: thread.id) != nil)
        app.listings = [ListingKey(account: "o1", mailbox: .label(id: "s-inbox")): Listing(threads: [thread])]
        #expect(app.filterSender(of: thread.id) == nil)
        #expect(app.filterForm(like: thread.id) == nil)
    }

    @Test func whatDoesNotGoTogetherIsLeftOut() async throws {
        let app = await started(engine())
        let folders = try form(app, in: "i1")
        folders.skipsInbox = true
        folders.places = ["Label_1"]
        #expect(folders.filter(known: []).moveTo == "Label_1")
        #expect(!folders.filter(known: []).archive)
        #expect(folders.filter(known: []).labelIds.isEmpty)
        folders.binsMail = true
        #expect(folders.filter(known: []).moveTo == nil)
        let labels = try form(app)
        labels.places = ["here", "gone"]
        // Gone, it is left out once it is saved; not while the account's are unknown.
        #expect(labels.filter(known: ["here"]).labelIds == ["here"])
        #expect(labels.filter(known: []).labelIds == ["here", "gone"])
    }

    // MARK: Counting

    @Test func aCountIsForTheSearchStillThere() async throws {
        let (engine, clock) = (engine(), TestClock())
        engine.state.withLock { $0.matching = ["from:cleo": 17, "from:dan": 3] }
        let app = await started(engine, clock: clock)
        let form = try form(app)
        let first = Task { await app.countMatches(form) }
        #expect(await eventually { clock.sleeping == 1 })
        #expect(form.isCounting)
        // Changed while it waits: the first is not even asked.
        form.match = FilterMatch(query: "from:dan")
        let second = Task { await app.countMatches(form) }
        #expect(await eventually { clock.sleeping == 2 })
        clock.advance(by: AppModel.filterCountWait)
        await first.value
        await second.value
        #expect(form.count == 3)
        #expect(!form.isCounting)
        #expect(!engine.calls.contains("countFilter g1 from:cleo"))
    }

    @Test func nothingIsCountedForASearchRefusedOrTooLong() async throws {
        let engine = engine()
        engine.state.withLock { state in
            state.matching = ["from:cleo": 17]
            state.filterProblem = .onlyGmailKnows
        }
        let app = await started(engine)
        app.clock.sleep = { _ in }
        let form = try form(app)
        await app.countMatches(form)
        #expect(form.count == nil && !form.isCounting)
        #expect(!engine.calls.contains { $0.hasPrefix("countFilter") })
        // A full account's new filter is still counted.
        engine.state.withLock { $0.filterProblem = .tooMany }
        await app.countMatches(form)
        #expect(form.count == 17)
        engine.fail("countFilterMatches", with: .Offline)
        await app.countMatches(form)
        #expect(form.count == nil && !form.isCounting)
        #expect(app.alert == nil)
        form.match = FilterMatch(query: String(repeating: "é", count: 260))
        await app.countMatches(form)
        #expect(form.count == nil && !form.isCounting)
    }

    // MARK: Saving

    @Test func aNewFilterGoesLastAndAChangedOneStaysInPlace() async throws {
        let engine = engine()
        let app = await started(engine)
        let new = try form(app)
        let kept = try #require(await app.save(new))
        #expect(app.filters["g1"]?.map(\.id) == ["f1", "f2", "f3", kept.id])
        await app.finishSaving(kept, from: new)
        #expect(app.toast?.text == "Filter created")

        let changed = try #require(app.filterForm("f2", in: "g1"))
        #expect(changed.stars)
        changed.binsMail = true
        let again = try #require(await app.save(changed))
        #expect(app.filters["g1"]?.map(\.id) == ["f1", "f2", "f3", kept.id])
        #expect(app.filters["g1"]?[1].trash == true)
        #expect(engine.calls.contains("saveFilter g1 f2 from:ben"))
        await app.finishSaving(again, from: changed)
        #expect(app.toast?.text == "Filter saved")
        #expect(!engine.calls.contains { $0.hasPrefix("applyFilter") })
    }

    @Test(arguments: [
        (FilterProblem.notASearch, FilterForm.Refusal.needsMatch), (.matchesEverything, .needsMatch), (.onlyGmailKnows, .cannotUse),
        (.noAction, .needsAction), (.tooMany, .tooMany),
    ])
    func aRefusalSaysWhyAndGoesAtTheNextChange(_ problem: FilterProblem, _ refusal: FilterForm.Refusal) async throws {
        let engine = engine()
        engine.state.withLock { $0.filterProblem = problem }
        let app = await started(engine)
        let form = try form(app)
        #expect(await app.save(form) == nil)
        #expect(form.refusal == refusal)
        #expect(!form.isSaving)
        #expect(app.filters["g1"]?.count == 3)
        #expect(!engine.calls.contains { $0.hasPrefix("saveFilter") })
        form.match.lines[0].typed = "x"
        #expect(form.refusal == nil)
    }

    @Test func aSearchTooLongOrAFailureKeepsThePage() async throws {
        let engine = engine()
        let app = await started(engine)
        // In bytes, as the engine measures it.
        let long = try form(app, String(repeating: "é", count: 251))
        #expect(await app.save(long) == nil)
        #expect(long.refusal == .cannotUse)
        engine.fail("saveFilter", with: .Failed(message: "disk"))
        let form = try form(app)
        #expect(await app.save(form) == nil)
        #expect(form.refusal == .notSaved)
        form.stars.toggle()
        #expect(form.refusal == nil)
    }

    @Test func twoTapsSaveOnce() async throws {
        let engine = engine()
        let app = await started(engine)
        let form = try form(app)
        async let one = app.save(form)
        async let two = app.save(form)
        let saved = await [one, two].compactMap(\.self)
        #expect(saved.count == 1)
        #expect(engine.calls.count { $0.hasPrefix("saveFilter") } == 1)
    }

    // MARK: Mail already there

    @Test func aFilterIsDoneToTheMailAlreadyThereWhenAsked() async throws {
        let engine = engine()
        engine.state.withLock { $0.applied = 2 }
        let app = await started(engine)
        let form = try form(app)
        form.appliesToExisting = true
        let kept = try #require(await app.save(form))
        let before = engine.calls.count
        await app.finishSaving(kept, from: form)
        #expect(app.toast?.text == "Done to 2 messages.")
        let after = engine.calls.dropFirst(before)
        let applied = try #require(after.firstIndex(of: "applyFilter g1 \(kept.id)"))
        // What is shown is listed again, after.
        #expect(after[applied...].contains { $0.hasPrefix("allInboxes") || $0 == "refresh g1" })
    }

    @Test func aFilterStaysWhenItCouldNotBeDoneToTheMailThere() async throws {
        let engine = engine()
        engine.fail("applyFilter", with: .Offline)
        let app = await started(engine)
        let form = try form(app)
        form.appliesToExisting = true
        let kept = try #require(await app.save(form))
        await app.finishSaving(kept, from: form)
        #expect(app.toast?.text.hasPrefix("It could not be applied") == true)
        #expect(app.filters["g1"]?.last?.id == kept.id)
        // Nothing there to do it to: not asked.
        form.count = 0
        await app.finishSaving(kept, from: form)
        #expect(engine.calls.count { $0.hasPrefix("applyFilter") } == 1)
    }

    @Test func noMailToChangeIsNotAFailure() async throws {
        let engine = engine()
        engine.state.withLock { $0.applied = 0 }
        let app = await started(engine)
        let new = try form(app)
        new.appliesToExisting = true
        let kept = try #require(await app.save(new))
        await app.finishSaving(kept, from: new)
        #expect(engine.calls.contains("applyFilter g1 \(kept.id)"))
        #expect(app.toast?.text == "Filter created")
        // No longer under way: it goes by itself.
        #expect(app.toast?.progress == nil && app.toast?.duration != nil)

        let changed = try #require(app.filterForm("f2", in: "g1"))
        changed.appliesToExisting = true
        let again = try #require(await app.save(changed))
        await app.finishSaving(again, from: changed)
        #expect(app.toast?.text == "Filter saved")
    }

    // MARK: Where it is said

    @Test func settingsShowsOnlyWhatItsFiltersSay() async {
        let app = await started(engine())
        app.showsSettings = true
        // Undo send opens the composer, which cannot open over Settings.
        app.show(Toast(icon: .send, text: "Sending…", action: .undoSend(UUID()), duration: nil))
        #expect(app.settingsToast == nil)
        #expect(app.windowToasts.map(\.text) == ["Sending…"])

        await app.deleteFilter("f2", in: "g1")
        #expect(app.settingsToast?.text == "Filter deleted")
        #expect(app.settingsToast?.action != nil)
        // Never twice.
        #expect(app.windowToasts.isEmpty)
        app.showsSettings = false
        #expect(app.settingsToast == nil)
        #expect(app.windowToasts.map(\.text) == ["Filter deleted"])
    }

    // MARK: Deleting

    @Test func aDeletedFilterComesBackInItsPlace() async throws {
        let engine = engine()
        let app = await started(engine)
        await app.deleteFilter("f2", in: "g1")
        #expect(app.filters["g1"]?.map(\.id) == ["f1", "f3"])
        #expect(engine.calls.contains("deleteFilter g1 f2"))
        #expect(app.toast?.text == "Filter deleted")
        // Undone from another account, it goes back to its own.
        app.accountID = "i1"
        await app.run(try #require(app.toast?.action))
        #expect(app.filters["g1"]?.map(\.query) == ["from:ana", "from:ben", "tea"])
        #expect(engine.state.withLock { $0.filters["g1"]?.map(\.query) } == ["from:ana", "from:ben", "tea"])
        #expect(engine.calls.contains("saveFilter g1 new from:ben"))
        #expect(engine.calls.contains("moveFilter g1 1"))
    }

    @Test func aFilterThatCannotBeDeletedIsBack() async {
        let engine = engine()
        engine.fail("deleteFilter", with: .Failed(message: "disk"))
        let app = await started(engine)
        await app.deleteFilter("f1", in: "g1")
        #expect(app.filters["g1"]?.map(\.id) == ["f1", "f2", "f3"])
        #expect(app.alert == .failed("disk"))
        #expect(app.toast == nil)
    }

    @Test func nothingComesBackToAnAccountThatIsGone() async throws {
        let engine = engine()
        let app = await started(engine)
        await app.deleteFilter("f1", in: "g1")
        let undo = try #require(app.toast?.action)
        #expect(await app.turnAccountOff("g1"))
        #expect(app.filters["g1"] == nil)
        await app.run(undo)
        #expect(app.filters["g1"] == nil)
        #expect(!engine.calls.contains { $0.hasPrefix("saveFilter") })
    }

    // MARK: Running

    @Test func whatArrivedWhileClosedIsSortedOncePerAccount() async {
        let engine = engine()
        engine.state.withLock { $0.swept = ["g1": 2] }
        let app = await started(engine)
        engine.fail("sweepFilters", with: .Offline)
        await app.refreshAll()
        await app.filterSweep?.value
        // The first failed, quietly, and is tried again; the other is done.
        #expect(app.sweptFilters.count == 1)
        #expect(app.alert == nil)
        await app.refreshAll()
        await app.filterSweep?.value
        #expect(app.sweptFilters == ["g1", "i1"])
        let calls = engine.calls
        #expect(calls.lastIndex { $0.hasPrefix("allInboxes") || $0 == "refresh g1" }! > calls.lastIndex(of: "sweep g1")!)
        await app.refreshAll()
        #expect(app.filterSweep == nil)
        #expect(engine.calls.count { $0.hasPrefix("sweep") } == 3)
    }

    @Test func aCheckThatFoundChangesListsAgainAnAccountWithFilters() async {
        for (account, lists) in [("g1", true), ("i1", false)] {
            let engine = engine()
            let app = await started(engine)
            app.isInFront = true
            engine.state.withLock {
                $0.changes[account] = SyncResult(cursor: "c", changedThreads: ["t"], newUnreadInbox: [], named: [], moreNew: 0, notify: true, expired: false)
            }
            await app.checkForNewMail(canAsk: false)
            let calls = engine.calls
            let after = calls.suffix(from: calls.firstIndex { $0.hasPrefix("check \(account)") }!)
            #expect(after.contains("refresh \(account)") == lists)
        }
    }

    @Test func aMicrosoftAccountWithFiltersIsToldByTheAppNotItsPush() async throws {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let app = Fixture.app(engine)
        (app.notifier as? FakeNotifier)?.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        await app.pushTokenArrived(Data([1, 2]))
        #expect(app.pushedAccounts == ["o1"])
        let form = try form(app, in: "o1")
        let kept = try #require(await app.save(form))
        await app.finishSaving(kept, from: form)
        // The extension would announce mail the filter reads or archives.
        #expect(app.pushedAccounts.isEmpty)
        #expect(!app.pushShows("o1"))
        await app.deleteFilter(kept.id, in: "o1")
        #expect(app.pushedAccounts == ["o1"])
    }

    @Test func filtersThatCannotBeReadCountAsSomeForPush() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let app = Fixture.app(engine)
        (app.notifier as? FakeNotifier)?.status = .allowed
        await app.start()
        await app.loadNotificationSettings()
        await app.pushTokenArrived(Data([1, 2]))
        #expect(app.pushedAccounts == ["o1"])

        app.filters["o1"] = nil
        engine.fail("filters", with: .Failed(message: "disk"), times: 100)
        await app.syncPush()
        #expect(app.pushTellsTooMuch("o1"))
        #expect(app.pushedAccounts.isEmpty)
        // Read again, and there are none: pushed as before.
        engine.state.withLock { $0.failures["filters"] = nil }
        await app.syncPush()
        #expect(!app.pushTellsTooMuch("o1"))
        #expect(app.pushedAccounts == ["o1"])
    }

    // MARK: Backup

    @Test func aBackupsFiltersAreReadAfterItIsImported() async throws {
        let engine = engine()
        let review = BackupReview(accounts: ["ana@gmail.com"], added: [], missing: [], filters: 1, trashFilters: 0, filtersLeftOut: 2)
        engine.state.withLock { $0.backupReview = review }
        let app = await started(engine)
        engine.state.withLock { $0.filters["g1"]?.append(MailFilter(id: "f4", query: "from:file", star: true)) }
        await app.importSettingsBackup(PendingBackupImport(name: "N.json", bytes: Data("{}".utf8), review: review))
        #expect(app.filters["g1"]?.map(\.id) == ["f1", "f2", "f3", "f4"])
        #expect(AppModel.importedSentence("N.json", review) == "Imported from “N.json”. 2 filters could not be added.")
    }

    // MARK: The sample

    @Test func theSampleSortsAsTheEngineWould() throws {
        let engine = SampleEngine()
        let work = SampleData.work.id
        #expect(try engine.filters(accountId: work).count == 2)
        #expect(try engine.countFilterMatches(accountId: work, query: "from:northwind.studio subject:launch") > 0)
        #expect(try engine.countFilterMatches(accountId: work, query: "from:nobody.example.com") == 0)
        let one = try engine.countFilterMatches(accountId: work, query: "from:linear.app")
        #expect(try engine.countFilterMatches(accountId: work, query: "from:linear.app OR from:stripe.com") > one)
        #expect(try engine.countFilterMatches(accountId: work, query: "from:linear.app -issues") == 0)
        func problem(_ query: String, star: Bool = true) throws -> FilterProblem? {
            try engine.filterProblem(accountId: work, filter: MailFilter(id: "", query: query, star: star))
        }
        #expect(try problem("") == .notASearch)
        #expect(try problem("category:promotions") == .onlyGmailKnows)
        #expect(try problem("-ad newer_than:7d") == .matchesEverything)
        #expect(try problem("from:ana", star: false) == .noAction)
        #expect(try problem("from:ana") == nil)
    }
}
