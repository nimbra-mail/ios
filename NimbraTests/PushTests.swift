import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// Push on a fake engine and a fake notification center: registering the device and the
/// accounts, renewing, stopping, the hint, nothing shown twice, the extension's words and
/// a push notification's tap.
@MainActor
struct PushTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let token = Data([0xAB, 0xCD, 0x01])

    /// Gmail, Microsoft and an account with its own servers, notifications allowed.
    private func signedIn(_ engine: FakeEngine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft, Fixture.imap])) async -> (AppModel, FakeNotifier) {
        let app = Fixture.app(engine)
        let notifier = app.notifier as! FakeNotifier
        notifier.status = .allowed
        app.clock.now = { [start] in start }
        await app.start()
        await app.loadNotificationSettings()
        return (app, notifier)
    }

    private func at(_ app: AppModel, _ date: Date) {
        app.clock.now = { date }
    }

    // MARK: Registering

    @Test func appDelegateEnsuresAppModelWhenClosed() async {
        let delegate = AppDelegate()
        #expect(delegate.app == nil)
        let app = delegate.ensureApp()
        #expect(delegate.app === app)
    }

    @Test func theTokenRegistersTheDeviceThenEachAccountThatCanBePushed() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft, Fixture.imap])
        let (app, _) = await signedIn(engine)
        await app.startPush()
        #expect((app.remoteRegistrar as! FakeRemoteRegistrar).asked == 1)
        // No token yet: nothing reaches the server.
        #expect(!engine.calls.contains { $0.hasPrefix("registerPushDevice") || $0.hasPrefix("enablePush") })

        await app.pushTokenArrived(token)
        let calls = engine.calls
        #expect(calls.contains("registerPushDevice abcd01"))
        #expect(calls.firstIndex(of: "registerPushDevice abcd01")! < calls.firstIndex(of: "enablePush g1")!)
        #expect(calls.contains("enablePush o1"))
        // Its own servers: the background refresh.
        #expect(!calls.contains("enablePush i1"))
        #expect(app.pushStore.account("o1")?.registration?.subscriptionID == "sub-o1")
        #expect(app.pushStore.device?.token == "abcd01")
        let device = engine.state.withLock { $0.pushDevices.first }
        #expect(device?.environment == .sandbox)
        #expect(device?.server.url == "https://push.nimbra.me")
        #expect(device.map { UUID(uuidString: $0.server.deviceId) != nil } == true)
        #expect(device?.server.deviceSecret.count == 43)
        // The extension's snapshot names both pushed accounts by their hints.
        let snapshot = PushSnapshot.load(from: app.pushStore.secrets)
        #expect(Set(snapshot?.accounts.values.map(\.accountID) ?? []) == ["g1", "o1"])
        #expect(snapshot?.notifications == true)
        // The picture sources that are on, in order, for a push's sender picture.
        #expect(snapshot?.pictureSourceIDs == [.apple, .business])
    }

    @Test func iOSIsAskedForTheTokenOnceARunAndOnlyWhenAllowed() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let app = Fixture.app(engine)
        (app.notifier as! FakeNotifier).status = .denied
        await app.start()
        await app.loadNotificationSettings()
        await app.startPush()
        let registrar = app.remoteRegistrar as! FakeRemoteRegistrar
        #expect(registrar.asked == 0)
        (app.notifier as! FakeNotifier).status = .allowed
        await app.loadNotificationSettings()
        await app.startPush()
        await app.startPush()
        #expect(registrar.asked == 1)
    }

    @Test func gmailWaitsForTheTopic() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        app.gmailTopic = nil
        await app.pushTokenArrived(token)
        #expect(!engine.calls.contains("enablePush g1"))
        #expect(engine.calls.contains("enablePush o1"))
    }

    // MARK: Renewing

    @Test func nothingIsAskedAgainUntilItIsDue() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let first = engine.calls.count

        // An hour later: the device and both accounts are current.
        at(app, start.addingTimeInterval(3600))
        await app.syncPush()
        #expect(engine.calls.count == first)

        // A day later: the device again, the accounts not yet.
        at(app, start.addingTimeInterval(25 * 3600))
        await app.syncPush()
        #expect(engine.calls.filter { $0.hasPrefix("registerPushDevice") }.count == 2)
        #expect(!engine.calls.contains { $0.hasPrefix("renewPush") })

        // Five days on, less than three are left of each: both renewed.
        at(app, start.addingTimeInterval(5 * 86_400))
        await app.syncPush()
        #expect(engine.calls.contains("renewPush g1"))
        #expect(engine.calls.contains("renewPush o1"))
        #expect(!engine.calls.dropFirst(first).contains { $0.hasPrefix("enablePush") })
    }

    @Test func aRenewPushRenewsItsAccountAtOnce() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let hint = try! #require(app.pushStore.account("o1")?.hint)
        let payload = try! #require(PushPayload(userInfo: ["n": ["v": 1, "p": "r", "a": hint]]))
        #expect(await app.pushArrived(payload))
        #expect(engine.calls.contains("renewPush o1"))
        #expect(!engine.calls.contains("renewPush g1"))
    }

    @Test func aNewTokenRegistersTheDeviceAgain() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        await app.pushTokenArrived(token)
        #expect(engine.calls.filter { $0.hasPrefix("registerPushDevice") } == ["registerPushDevice abcd01"])
        await app.pushTokenArrived(Data([0x01, 0x02]))
        #expect(engine.calls.contains("registerPushDevice 0102"))
        #expect(app.pushStore.device?.token == "0102")
    }

    @Test func aDeviceTheServerForgotIsRegisteredAgainOnce() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        engine.fail("enablePush", with: .UnknownDevice)
        await app.pushTokenArrived(token)
        #expect(engine.calls.filter { $0.hasPrefix("registerPushDevice") }.count == 2)
        #expect(engine.calls.filter { $0 == "enablePush o1" }.count == 2)
        #expect(app.pushStore.account("o1")?.registration != nil)
    }

    @Test func aRejectedDeviceGetsANewKeyAndEveryAccountAgain() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let before = try! #require(app.pushStore.server())
        // Five days on, the server refuses the device's key at the first renewal.
        at(app, start.addingTimeInterval(5 * 86_400))
        engine.fail("renewPush", with: .DeviceRejected)
        await app.syncPush()
        let after = try! #require(app.pushStore.server())
        #expect(after.deviceId != before.deviceId)
        #expect(after.deviceSecret != before.deviceSecret && after.deviceSecret.count == 43)
        let devices = engine.state.withLock { $0.pushDevices.map(\.server.deviceId) }
        #expect(devices.last == after.deviceId)
        // Both enabled again for the new device, each ending what it had.
        #expect(engine.calls.filter { $0 == "enablePush g1" || $0 == "enablePush o1" }.count == 4)
        #expect(engine.state.withLock { $0.pushReplaced.suffix(2).allSatisfy { $0 != nil } })
        #expect(app.pushStore.account("o1")?.registration != nil)
    }

    @Test func signingInAgainEnablesOverWhatIsKept() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        await app.syncPush(reenabling: ["o1"])
        #expect(engine.calls.filter { $0 == "enablePush o1" }.count == 2)
        #expect(engine.state.withLock { $0.pushReplaced.last??.subscriptionId } == "sub-o1")
    }

    @Test func aSignInMadeBeforePushStaysOnTheBackgroundRefresh() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        engine.fail("enablePush", with: .NeedsConsent(accountId: "o1"))
        await app.pushTokenArrived(token)
        #expect(app.pushNeedsConsent == ["o1"])
        #expect(app.pushStore.account("o1")?.registration == nil)
        // Not asked again at every sync.
        at(app, start.addingTimeInterval(3600))
        await app.syncPush()
        #expect(engine.calls.filter { $0 == "enablePush o1" }.count == 1)
        #expect(!app.pushShows("o1"))
    }

    // MARK: Stopping

    @Test func removingAnAccountStopsItsPushFirst() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        await app.removeAccount("o1")
        let calls = engine.calls
        let stopped = calls.firstIndex(of: "disablePush o1")
        let removed = calls.firstIndex(of: "remove o1")
        #expect(stopped != nil && removed != nil && stopped! < removed!)
        #expect(app.pushStore.account("o1") == nil)
        #expect(PushSnapshot.load(from: app.pushStore.secrets)?.accounts.values.map(\.accountID) == ["g1"])
    }

    @Test func removingGoesOnWhenThePushCannotBeStopped() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        engine.fail("disablePush", with: .Offline)
        await app.removeAccount("o1")
        #expect(engine.calls.contains("remove o1"))
        #expect(app.accounts.map(\.id) == ["g1"])
    }

    @Test func anAccountsSwitchOffStopsItsPushAndOnBringsItBack() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        await app.setNotifies(false, for: "g1")
        #expect(engine.calls.contains("disablePush g1"))
        #expect(!engine.calls.contains("disablePush o1"))
        #expect(app.pushStore.account("g1")?.registration == nil)
        await app.setNotifies(true, for: "g1")
        #expect(engine.calls.filter { $0 == "enablePush g1" }.count == 2)
    }

    @Test func notificationsOffStopsEveryAccountsPush() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        engine.state.withLock { $0.preferences.notifications = false }
        await app.notificationPreferencesChanged()
        #expect(engine.calls.contains("disablePush g1"))
        #expect(engine.calls.contains("disablePush o1"))
        #expect(PushSnapshot.load(from: app.pushStore.secrets)?.accounts.isEmpty == true)
    }

    @Test func notificationsTurnedOffInIOSStopEveryAccountsPush() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, notifier) = await signedIn(engine)
        await app.pushTokenArrived(token)
        notifier.status = .denied
        await app.syncPush()
        #expect(engine.calls.contains("disablePush o1"))
    }

    @Test func aPushThatCouldNotBeStoppedIsTriedAgain() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        engine.fail("disablePush", with: .Offline)
        await app.setNotifies(false, for: "o1")
        #expect(app.pushStore.account("o1")?.registration != nil)
        await app.syncPush()
        #expect(engine.calls.filter { $0 == "disablePush o1" }.count == 2)
        #expect(app.pushStore.account("o1")?.registration == nil)
    }

    // MARK: The hint

    @Test func theHintIsRandomAndNeverAnAddress() async {
        let store = PushStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!, secrets: MemorySecrets())
        let hints = (0..<200).map { store.hint(for: "a\($0)") }
        #expect(Set(hints).count == 200)
        for hint in hints {
            #expect(!hint.contains("@"))
            #expect(!hint.contains(" "))
            #expect((1...128).contains(hint.count))
            #expect(hint.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") })
        }
        // Kept: the same hint every time.
        #expect(store.hint(for: "a1") == hints[1])

        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let targets = engine.state.withLock { $0.pushTargets }
        #expect(targets.count == 2)
        #expect(targets.allSatisfy { !$0.hint.contains("@") && !$0.hint.contains("ana") })
        #expect(targets.allSatisfy { $0.gmailTopic == "projects/nimbra-test/topics/gmail-push" })
    }

    @Test func theDeviceIsRegisteredAgainWhenAnythingChangedOrADayPassed() {
        let record = PushStore.DeviceRecord(token: "ab", environment: .sandbox, gmailMode: .background, at: start)
        #expect(record.isCurrent(token: "ab", environment: .sandbox, gmailMode: .background, now: start.addingTimeInterval(3600)))
        #expect(!record.isCurrent(token: "cd", environment: .sandbox, gmailMode: .background, now: start))
        #expect(!record.isCurrent(token: "ab", environment: .production, gmailMode: .background, now: start))
        #expect(!record.isCurrent(token: "ab", environment: .sandbox, gmailMode: .alert, now: start))
        #expect(!record.isCurrent(token: "ab", environment: .sandbox, gmailMode: .background, now: start.addingTimeInterval(86_400)))
        // A clock set back is not trusted.
        #expect(!record.isCurrent(token: "ab", environment: .sandbox, gmailMode: .background, now: start.addingTimeInterval(-60)))
    }

    @Test func theEnvironmentIsTheProfiles() {
        let development = Data("<plist><key>aps-environment</key>\n\t<string>development</string></plist>".utf8)
        let production = Data("<plist><key>aps-environment</key><string>production</string></plist>".utf8)
        #expect(PushEnvironmentReader.environment(profile: development, fallback: .production) == .sandbox)
        #expect(PushEnvironmentReader.environment(profile: production, fallback: .sandbox) == .production)
        #expect(PushEnvironmentReader.environment(profile: nil, fallback: .production) == .production)
        #expect(PushEnvironmentReader.environment(profile: Data("<plist/>".utf8), fallback: .sandbox) == .sandbox)
    }

    // MARK: Nothing twice

    private func news(_ rows: [NimbraCore.ThreadRow]) -> SyncResult {
        SyncResult(
            cursor: "c2", changedThreads: rows.map(\.id), newUnreadInbox: rows.map(\.id),
            named: rows, moreNew: 1, notify: true, expired: false
        )
    }

    @Test func theAppHoldsBackWhatALiveMicrosoftPushShowsThenShowsWhatItMissed() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft, Fixture.imap])
        let (app, notifier) = await signedIn(engine)
        await app.pushTokenArrived(token)
        #expect(app.pushShows("o1"))
        #expect(!app.pushShows("i1"))

        // The extension showed t1; t2's push has not come (yet).
        app.notificationLedger.record("acct:o1:t1", at: start)
        let t1 = Fixture.row("t1", unread: true, at: 1_800_000_000 - 60)
        let t2 = Fixture.row("t2", unread: true, at: 1_800_000_000 - 30)
        engine.state.withLock { state in
            state.changes["o1"] = news([t1, t2])
            state.changes["i1"] = news([Fixture.row("x", unread: true)])
            state.cached[ListingKey(account: "o1", mailbox: .inbox)] = [t1, t2]
        }
        await app.checkForNewMail(canAsk: false)
        // Only the account the push does not cover shows its mail (and its summary).
        #expect(notifier.shown.map(\.id) == ["acct:i1:x", "acct:i1:more"])
        #expect(app.notificationStore.waitingForPush.map(\.id) == ["acct:o1:t2"])

        // Five minutes on: still waiting for the push.
        at(app, start.addingTimeInterval(5 * 60))
        await app.checkForNewMail(canAsk: false)
        #expect(notifier.shown.count == 2)

        // Ten minutes after it came, the push never showed it: the app does.
        at(app, start.addingTimeInterval(10 * 60))
        await app.checkForNewMail(canAsk: false)
        #expect(notifier.shown.map(\.id) == ["acct:i1:x", "acct:i1:more", "acct:o1:t2"])
        #expect(notifier.shown.last?.title == "Ben" && notifier.shown.last?.subtitle == "Subject t2")
        #expect(app.notificationStore.waitingForPush.isEmpty)
        // Never t1, which the push showed.
        #expect(!notifier.shown.contains { $0.id == "acct:o1:t1" })
    }

    @Test func theSafetyNetSkipsWhatThePushShowedLateOrWasReadMeanwhile() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, notifier) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let late = Fixture.row("late", unread: true)
        let read = Fixture.row("read", unread: true)
        engine.state.withLock { $0.changes["o1"] = news([late, read]) }
        await app.checkForNewMail(canAsk: false)
        #expect(app.notificationStore.waitingForPush.count == 2)

        // The push for "late" came after the check; "read" was read on the Mac.
        app.notificationLedger.record("acct:o1:late", at: start.addingTimeInterval(20))
        engine.state.withLock { $0.cached[ListingKey(account: "o1", mailbox: .inbox)] = [Fixture.row("read", unread: false)] }
        at(app, start.addingTimeInterval(11 * 60))
        await app.checkForNewMail(canAsk: false)
        #expect(notifier.shown.isEmpty)
        #expect(app.notificationStore.waitingForPush.isEmpty)
    }

    @Test func anOlderPushOfTheSameThreadDoesNotCoverNewMail() {
        let ledger = NotificationLedger(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        ledger.record("acct:o1:t", at: start)
        #expect(ledger.covers("acct:o1:t", mailAt: start.addingTimeInterval(-3600)))
        // The sender's clock a little ahead.
        #expect(ledger.covers("acct:o1:t", mailAt: start.addingTimeInterval(120)))
        // A reply an hour after the first push.
        #expect(!ledger.covers("acct:o1:t", mailAt: start.addingTimeInterval(3600)))
        #expect(!ledger.covers("acct:o1:other", mailAt: start))
        // Kept 48 hours.
        ledger.record("acct:o1:new", at: start.addingTimeInterval(49 * 3600))
        #expect(ledger.shown("acct:o1:t") == nil)
        #expect(ledger.shown("acct:o1:new") != nil)
    }

    @Test func waitingRowsMergeAndFallDueAfterTenMinutes() {
        let a = WaitingNote(id: "acct:o1:a", account: "o1", thread: "a", since: start)
        let later = WaitingNote(id: "acct:o1:a", account: "o1", thread: "a", since: start.addingTimeInterval(60))
        let b = WaitingNote(id: "acct:o1:b", account: "o1", thread: "b", since: start.addingTimeInterval(300))
        let merged = PushOwnership.merge([later], [a, b])
        #expect(merged == [a, b])
        let (due, waiting) = PushOwnership.due(merged, now: start.addingTimeInterval(600))
        #expect(due == [a])
        #expect(waiting == [b])
    }

    // MARK: Every folder

    @Test func aRegistrationKeepsWhatEveryFolderAddsAndOneKeptBeforeReadsAsTheInbox() throws {
        let both = PushRegistration(
            provider: .graph, expiresAtMs: 1_800_000_000_000, cursor: nil, subscriptionId: "sub-o1",
            allFolders: true, foldersSubscriptionId: "sub-o1-all"
        )
        let kept = PushStore.Registration(both)
        let read = try JSONDecoder().decode(PushStore.Registration.self, from: JSONEncoder().encode(kept))
        #expect(read == kept)
        #expect(read.engine == both)

        // In the store, as an account's push.
        let store = PushStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!, secrets: MemorySecrets())
        store.setAccount(PushStore.AccountPush(hint: "h1", registration: kept), for: "o1")
        #expect(store.account("o1")?.registration?.engine == both)

        // Written by a build before every folder could be pushed.
        let old = Data(#"{"graph":true,"expiresAtMs":1800000000000,"subscriptionID":"sub-o1"}"#.utf8)
        let before = try JSONDecoder().decode(PushStore.Registration.self, from: old)
        #expect(!before.allFolders)
        #expect(before.foldersSubscriptionID == nil)
        #expect(before.engine == PushRegistration(provider: .graph, expiresAtMs: 1_800_000_000_000, cursor: nil, subscriptionId: "sub-o1"))
    }

    @Test func notifyAboutAllFoldersRenewsEveryPushedAccountAndKeepsWhatItAnswers() async {
        let engine = FakeEngine(accounts: [Fixture.gmail, Fixture.microsoft, Fixture.imap])
        let (app, _) = await signedIn(engine)
        await app.pushTokenArrived(token)
        engine.state.withLock {
            $0.pushAnswers["o1"] = PushRegistration(
                provider: .graph, expiresAtMs: 1_800_600_000_000, cursor: nil, subscriptionId: "sub-o1",
                allFolders: true, foldersSubscriptionId: "sub-o1-all"
            )
        }
        await app.setPreference(\.notifyAllFolders, true)
        #expect(engine.state.withLock { $0.preferences.notifyAllFolders })
        #expect(engine.calls.contains("renewPush g1"))
        #expect(engine.calls.contains("renewPush o1"))
        #expect(!engine.calls.contains("renewPush i1"))
        let kept = app.pushStore.account("o1")?.registration
        #expect(kept?.allFolders == true)
        #expect(kept?.foldersSubscriptionID == "sub-o1-all")
        // Renewing hands the engine what was kept, the second subscription included.
        let renewals = engine.calls.filter { $0.hasPrefix("renewPush") }.count
        await app.setPreference(\.notifyAllFolders, false)
        #expect(engine.calls.filter { $0.hasPrefix("renewPush") }.count == renewals + 2)
    }

    @Test func aFoldersPushNotifiesOnlyTheMailFiledOutsideTheInbox() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft, Fixture.imap])
        let (app, notifier) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let hint = try! #require(app.pushStore.account("o1")?.hint)
        // The inbox's t1 came as the inbox push's alert; f1 and f2 were filed in folders,
        // with one more filed the engine did not name.
        let t1 = Fixture.row("t1", unread: true)
        let f1 = Fixture.row("f1", unread: true, labels: ["Receipts"])
        let f2 = Fixture.row("f2", unread: true, labels: ["Travel"])
        engine.state.withLock { state in
            state.changes["o1"] = SyncResult(
                cursor: "c2", changedThreads: ["t1", "f1", "f2", "f3"], newUnreadInbox: ["t1"],
                named: [t1, f1, f2], moreNew: 2, notify: true, expired: false, newUnreadElsewhere: ["f1", "f2", "f3"]
            )
        }
        let payload = try! #require(PushPayload(userInfo: ["aps": ["content-available": 1], "n": ["v": 1, "p": "f", "a": hint]]))
        #expect(await app.pushArrived(payload))
        // Only the pushed account was asked.
        #expect(engine.calls.contains("check o1 -"))
        #expect(!engine.calls.contains { $0.hasPrefix("check i1") })
        #expect(notifier.shown.map(\.id) == ["acct:o1:f1", "acct:o1:f2", "acct:o1:more"])
        #expect(notifier.shown.last?.body == "1 more new message")
        // The same look and buttons as the inbox's, marked as filed outside the inbox.
        var filed = MailNotification.thread(f1, account: "o1", sound: true, soundName: NotificationSoundOption.nimbraChime.rawValue)
        filed.elsewhere = true
        #expect(notifier.shown.first == filed)
        #expect(notifier.shown.first?.hasActions == true)
        // The inbox's waits for its push, as a check holds it.
        #expect(app.notificationStore.waitingForPush.map(\.id) == ["acct:o1:t1"])
        #expect(app.notificationStore.cursor("o1") == "c2")

        // A push for no account kept here does nothing.
        let stranger = try! #require(PushPayload(userInfo: ["n": ["v": 1, "p": "f", "a": "unknown"]]))
        #expect(await app.pushArrived(stranger) == false)
    }

    @Test func aFoldersPushForAMutedAccountShowsNothing() async {
        let engine = FakeEngine(accounts: [Fixture.microsoft])
        let (app, notifier) = await signedIn(engine)
        await app.pushTokenArrived(token)
        let hint = try! #require(app.pushStore.account("o1")?.hint)
        app.notificationsMuted.insert("o1")
        app.notificationStore.muted = ["o1"]
        engine.state.withLock { state in
            state.changes["o1"] = SyncResult(
                cursor: "c2", changedThreads: ["f1"], newUnreadInbox: [], named: [Fixture.row("f1", unread: true, labels: ["Receipts"])],
                moreNew: 0, notify: true, expired: false, newUnreadElsewhere: ["f1"]
            )
        }
        #expect(await app.pushArrived(try! #require(PushPayload(userInfo: ["n": ["v": 1, "p": "f", "a": hint]]))))
        #expect(notifier.shown.isEmpty)
    }

    @Test func withoutPushTheCheckNotifiesFiledMailWithTheInboxs() async {
        // An account with its own servers: the background refresh's check names both.
        let engine = FakeEngine(accounts: [Fixture.imap])
        let (app, notifier) = await signedIn(engine)
        let t1 = Fixture.row("t1", unread: true)
        let f1 = Fixture.row("f1", unread: true, labels: ["Receipts"])
        engine.state.withLock { state in
            state.changes["i1"] = SyncResult(
                cursor: "c2", changedThreads: ["t1", "f1"], newUnreadInbox: ["t1"], named: [t1, f1],
                moreNew: 0, notify: true, expired: false, newUnreadElsewhere: ["f1"]
            )
        }
        await app.checkForNewMail(canAsk: false)
        #expect(notifier.shown.map(\.id) == ["acct:i1:t1", "acct:i1:f1"])
    }

    @Test func aCheckSplitsTheInboxsMailFromWhatWasFiled() {
        let t1 = Fixture.row("t1", unread: true)
        let f1 = Fixture.row("f1", unread: true, labels: ["Receipts"])
        let result = SyncResult(
            cursor: "c", changedThreads: [], newUnreadInbox: ["t1", "t2"], named: [t1, f1],
            moreNew: 3, notify: true, expired: false, newUnreadElsewhere: ["f1", "f2", "f3"]
        )
        let (inbox, elsewhere) = MailNotification.split(result)
        #expect(inbox == [t1])
        #expect(elsewhere.named == [f1])
        #expect(elsewhere.moreNew == 2)
        // Nothing filed (Notify about: Inbox): nothing elsewhere.
        let plain = SyncResult(cursor: "c", changedThreads: [], newUnreadInbox: ["t1"], named: [t1], moreNew: 0, notify: true, expired: false)
        #expect(MailNotification.split(plain).inbox == [t1])
        #expect(MailNotification.newMail(MailNotification.split(plain).elsewhere, account: "o1", muted: false, sound: true).isEmpty)
    }

    // MARK: The extension's words

    private let outlook = PushSnapshot.Account(accountID: "o1", address: "ana@outlook.com")

    @Test func aGraphPushReadsAsTheAppsOwnNotification() {
        let item = PushItem(
            threadId: "t1", sender: "Ben", senderAddress: "ben@example.com", subject: "Lunch?", snippet: "Friday at one", timestampMs: 0,
            authenticity: .pass
        )
        let alert = PushAlert.news(PushNews(cursor: nil, items: [item], more: 0, expired: false), account: outlook, sound: true)
        #expect(alert.title == "Ben")
        #expect(alert.subtitle == "Lunch?")
        #expect(alert.body == "Friday at one")
        // The same id, group and actions as the app's notification for the thread.
        let row = Fixture.row("t1", unread: true)
        let own = MailNotification.thread(row, account: "o1", sound: true)
        #expect(alert.notificationID == own.id)
        #expect(alert.notificationID == "acct:o1:t1")
        #expect(alert.threadIdentifier == own.group)
        #expect(alert.category == SystemNotifier.category)
        #expect(alert.sound && !alert.passive)
        #expect(MailNotification.parse(alert.notificationID!)?.thread == "t1")
    }

    @Test func nothingNamedIsQuietAndAFailureIsGeneric() {
        let quiet = PushAlert.news(PushNews(cursor: nil, items: [], more: 0, expired: false), account: outlook, sound: true)
        #expect(quiet.passive && !quiet.sound)
        #expect(quiet.notificationID == nil && quiet.category == nil)
        let generic = PushAlert.generic(outlook, sound: true)
        #expect(generic.title == "ana@outlook.com")
        #expect(generic.body == "New message")
        #expect(generic.threadIdentifier == "acct:o1")
        #expect(generic.sound && !generic.passive)
        #expect(PushAlert.generic(nil, sound: false).title == "Nimbra")
    }

    @Test func pushPayloadsAreReadAsTheContractSays() {
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "m", "a": "h1", "m": "AAMk"]])?.kind == .graphMessage(id: "AAMk"))
        #expect(PushPayload(userInfo: ["aps": ["content-available": 1], "n": ["v": 1, "p": "g", "a": "h1", "h": "42"]])?.kind == .gmailChange(historyID: "42"))
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "r", "a": "h1"]])?.kind == .renew)
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "r", "a": "h1"]])?.hint == "h1")
        // Microsoft, every folder: a silent wake naming only the account.
        let folders = PushPayload(userInfo: ["aps": ["content-available": 1], "n": ["v": 1, "p": "f", "a": "h1"]])
        #expect(folders?.kind == .folderChange)
        #expect(folders?.hint == "h1")
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "f"]]) == nil)
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "x", "a": "h1"]]) == nil)
        // Not Nimbra's, another version, no hint, a Graph push without its message.
        #expect(PushPayload(userInfo: ["aps": ["alert": "hi"]]) == nil)
        #expect(PushPayload(userInfo: ["n": ["v": 2, "p": "r", "a": "h1"]]) == nil)
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "r"]]) == nil)
        #expect(PushPayload(userInfo: ["n": ["v": 1, "p": "m", "a": "h1"]]) == nil)
    }

    // MARK: Answering a push's notification

    @Test func aPushsNotificationIsAnsweredByTheIdInItsUserInfo() async {
        #expect(NotificationID.of(identifier: "8C2E-APNS", userInfo: [NotificationID.userInfoKey: "acct:o1:t1"]) == "acct:o1:t1")
        #expect(NotificationID.of(identifier: "acct:o1:t1", userInfo: [:]) == "acct:o1:t1")
        #expect(NotificationID.of(identifier: "8C2E-APNS", userInfo: [NotificationID.userInfoKey: "nonsense"]) == "8C2E-APNS")

        let engine = FakeEngine(accounts: [Fixture.microsoft])
        engine.state.withLock { $0.cached[ListingKey(account: "o1", mailbox: .inbox)] = [Fixture.row("t1"), Fixture.row("t2")] }
        let (app, notifier) = await signedIn(engine)
        let info: [AnyHashable: Any] = ["n": ["v": 1, "p": "m", "a": "h", "m": "AAMk"], NotificationID.userInfoKey: "acct:o1:t1"]

        // A tap opens the thread pushed in the Inbox.
        await app.answerNotification(
            id: NotificationID.of(identifier: "8C2E-APNS", userInfo: info),
            action: "com.apple.UNNotificationDefaultActionIdentifier", delivered: "8C2E-APNS"
        )
        #expect(app.notifiedThread?.id == MailThread.ID(account: "o1", thread: "t1"))

        // Mark as read takes the push's own notification away.
        notifier.delivered = ["APNS-2"]
        await app.answerNotification(id: "acct:o1:t2", action: SystemNotifier.markRead, delivered: "APNS-2")
        #expect(engine.calls.contains("apply t2 markRead"))
        #expect(notifier.delivered.isEmpty)
    }

    // MARK: Senders' pictures

    @Test func aSnapshotWrittenBeforePictureSourcesStillReadsAndGivesNone() throws {
        let old = Data(#"{"accounts":{"h1":{"accountID":"o1","address":"ana@outlook.com","blocked":[],"muted":false}},"notifications":true,"sound":true}"#.utf8)
        let snapshot = try JSONDecoder().decode(PushSnapshot.self, from: old)
        #expect(snapshot.accounts["h1"]?.accountID == "o1")
        #expect(snapshot.pictureSourceIDs.isEmpty)
    }

    @Test func pictureSourcesKeepTheirOrderAndLeaveOutWhatIsUnknown() {
        var snapshot = PushSnapshot()
        snapshot.pictureSources = ["website", "someday", "gravatar"]
        #expect(snapshot.pictureSourceIDs == [.website, .gravatar])
        for id in [AvatarSourceId.apple, .business, .gravatar, .website, .google] {
            #expect(AvatarSourceId(snapshotID: id.snapshotID) == id)
        }
    }
}
