import Foundation
import NimbraCore

/// Push: new mail the moment it arrives, through Nimbra's push server (`docs/push.md` in
/// nimbra-core). A thin layer over the engine's push calls:
///
/// - **The device** is registered (`registerPushDevice`) when iOS gives the APNs token and
///   it, the environment or the Gmail mode changed, or a day has passed.
/// - **Each account** whose notifications are on is pushed (`enablePush`), renewed before
///   it ends or when the server asks (`renewPush`), and stopped (`disablePush`) when its
///   switch or notifications go off and before it is removed. Microsoft's push is an alert
///   the Notification Service Extension fills in; Gmail's wakes the app to check
///   (`PushConfig.gmailMode`). Accounts with their own servers stay on the background
///   refresh, and so does one signed in before Nimbra asked for push (`pushNeedsConsent`).
/// - **What the extension reads** (`PushSnapshot`) is written whenever it changes.
/// - **Nothing shows twice**: the app's check holds back what a live Microsoft push shows
///   (`PushOwnership`), with a ten-minute safety net.
///
/// It runs from the launch and every return to the front (`stayOnTime`), the background
/// refresh, the notification settings, sign-in and removing an account.
extension AppModel {
    // MARK: Starting

    /// Asks iOS for the APNs token once a run when notifications are allowed (it answers
    /// through `AppDelegate`), and brings push in line with the settings.
    func startPush() async {
        if notificationPermission == .allowed, !pushRequested {
            pushRequested = true
            remoteRegistrar.register()
        }
        await syncPush()
    }

    /// iOS gave the APNs token.
    func pushTokenArrived(_ token: Data) async {
        apnsToken = token.map { String(format: "%02x", $0) }.joined()
        await syncPush()
    }

    /// A silent push from the server: renew the account's push, check Gmail for new mail,
    /// or check a Microsoft account pushed for every folder. Whether there was something
    /// to do.
    func pushArrived(_ payload: PushPayload) async -> Bool {
        switch payload.kind {
        case .graphMessage:
            // An alert: the extension showed it.
            return false
        case .gmailChange:
            return await runBackgroundRefresh()
        case .renew:
            do throws(MailError) { try await openEngine() } catch { return false }
            if accounts.isEmpty { await reloadAccounts() }
            await loadNotificationSettings()
            guard let account = pushStore.account(hint: payload.hint, among: accounts.map(\.id)) else { return false }
            await syncPush(renewing: [account])
            await flush()
            return true
        case .folderChange:
            return await checkPushedFolders(hint: payload.hint)
        }
    }

    /// Microsoft's every-folder wake: the account's changes, with only the mail filed
    /// outside the inbox notified (its inbox mail came as the inbox push's alerts, so it is
    /// held back as `checkForNewMail` holds it). Whether the account was found.
    private func checkPushedFolders(hint: String) async -> Bool {
        do throws(MailError) { try await openEngine() } catch { return false }
        if accounts.isEmpty { await reloadAccounts() }
        await loadNotificationSettings()
        guard let account = pushStore.account(hint: hint, among: accounts.map(\.id)) else { return false }
        let checked = await checkForNewMail(canAsk: false, only: [account], waitForGate: .seconds(10))
        guard checked else { return false }
        // MARK: Widgets
        await listChangedInboxes()
        await updateBadge()
        await flush()
        return true
    }

    // MARK: Keeping in line

    /// Registers the device when due, then pushes each account that should be, renews
    /// those about to end (and `renewing`), enables `reenabling` again over what is kept
    /// (a new sign-in), and stops the others. A device whose key the server refused gets a
    /// new id and secret, and every account is enabled again for it. Network, only for
    /// what is due.
    func syncPush(renewing: Set<Account.ID> = [], reenabling: Set<Account.ID> = []) async {
        guard !isSyncingPush, let host, var server = pushStore.server() else { return }
        isSyncingPush = true
        defer { isSyncingPush = false }
        // Read now: a sync must never stop every account's push on a permission not read yet.
        notificationPermission = await notifier.permission()
        guard let preferences = await engine(work: { $0.preferences() }) else { return }
        let on = preferences.notifications && notificationPermission == .allowed
        // Which accounts tell of important mail only decides which are pushed (`pushTellsTooMuch`).
        for account in accounts where account.kind == .microsoft && categories[account.id] == nil {
            await loadCategories(account.id)
        }
        if accounts.contains(where: { $0.kind == .microsoft }) { await loadGatekeeper() }
        // MARK: Filters: and so does an account that has some.
        for account in accounts where account.kind == .microsoft && filters[account.id] == nil {
            await loadFilters(account.id)
        }
        var reenabling = reenabling
        for round in 0..<2 {
            var deviceReady = false
            if on, let token = apnsToken ?? pushStore.device?.token {
                deviceReady = await registerDevice(server, token: token, host: host)
            }
            let rejected = await pushEach(on: on, deviceReady: deviceReady, server: server, renewing: renewing, reenabling: reenabling, host: host)
            guard rejected, round == 0 else { break }
            pushStore.resetDevice()
            guard let fresh = pushStore.server() else { break }
            server = fresh
            reenabling = Set(accounts.map(\.id))
        }
        await writePushSnapshot(preferences)
    }

    /// One pass over the accounts. Whether the server refused the device's key.
    private func pushEach(
        on: Bool, deviceReady: Bool, server: PushServer, renewing: Set<Account.ID>, reenabling: Set<Account.ID>, host: EngineHost
    ) async -> Bool {
        let now = clock.now()
        // One turned off keeps no push: stopping it needs nothing of the account opened.
        for account in allAccounts {
            let registration = pushStore.account(account.id)?.registration
            guard on, !account.isOff, notifies(account.id), canPush(account), !pushTellsTooMuch(account.id) else {
                if let registration {
                    await stopPush(account.id, server: server, registration: registration, host: host)
                }
                continue
            }
            guard deviceReady else { continue }
            let step: PushStep
            if reenabling.contains(account.id) {
                step = .enable(replacing: registration)
            } else if let registration {
                guard registration.isDue(now: now) || renewing.contains(account.id) else { continue }
                step = .renew(registration)
            } else {
                guard !pushNeedsConsent.contains(account.id) else { continue }
                step = .enable(replacing: nil)
            }
            if await pushAccount(account.id, step, server: server, host: host) == .deviceRejected { return true }
        }
        return false
    }

    /// Stops the account's push before it is removed: it needs the account's sign-in.
    /// Removal goes on whatever the server says.
    func stopPushBeforeRemoving(_ id: Account.ID) async {
        guard let host, let registration = pushStore.account(id)?.registration, let server = pushStore.server() else { return }
        await stopPush(id, server: server, registration: registration, host: host)
    }

    /// The account was removed: nothing of its push stays.
    func forgetPush(_ id: Account.ID) async {
        pushStore.forget(id)
        pushNeedsConsent.remove(id)
        await writePushSnapshot()
    }

    /// The accounts pushed now (a registration kept).
    var pushedAccounts: Set<Account.ID> {
        Set(accounts.map(\.id).filter { pushStore.account($0)?.registration != nil })
    }

    /// Whether the account's new mail is shown by its push (Microsoft, while live): the
    /// app's own check then holds it back (`PushOwnership`).
    func pushShows(_ id: Account.ID) -> Bool {
        guard pushStore.device != nil, !pushTellsTooMuch(id), let registration = pushStore.account(id)?.registration else { return false }
        return registration.graph && registration.expires > clock.now()
    }

    /// Whether the account's push would tell of mail it was asked not to: Microsoft's is filled
    /// in by the extension, which cannot tell what is important (`setImportantOnly`), nor who
    /// waits in Gatekeeper, nor what a filter reads, archives or bins (only the app's own check
    /// runs them). A Gatekeeper or filters that could not be read count as on. Such an account
    /// is not pushed: the app's own check tells, as for an account without push.
    func pushTellsTooMuch(_ id: Account.ID) -> Bool {
        guard account(id)?.kind == .microsoft else { return false }
        let hasFilters = filters[id].map { !$0.isEmpty } ?? unreadableFilters.contains(id)
        return notifiesImportantOnly(id) || gatekeeperOn.contains(id) || gatekeeperUnknown.contains(id) || hasFilters
    }

    // MARK: Steps

    /// Gmail needs Nimbra's topic in this build; an account with its own servers has no push,
    /// nor a JMAP one (the engine says Unsupported): their new mail comes by watching the
    /// server in the foreground and by Background Refresh.
    private func canPush(_ account: Account) -> Bool {
        switch account.kind {
        case .gmail: gmailTopic != nil
        case .microsoft: true
        case .imap, .jmap: false
        }
    }

    /// Registers the device when its token, environment or mode changed, or a day passed.
    /// Whether it is registered.
    private func registerDevice(_ server: PushServer, token: String, host: EngineHost, force: Bool = false) async -> Bool {
        let environment = pushEnvironment
        let mode = PushConfig.gmailMode
        let now = clock.now()
        if !force, pushStore.device?.isCurrent(token: token, environment: environment, gmailMode: mode, now: now) == true {
            return true
        }
        do throws(MailError) {
            try await host.call { try $0.registerPushDevice(server: server, apnsToken: token, environment: environment, gmailMode: mode) }
        } catch {
            return false
        }
        pushStore.device = PushStore.DeviceRecord(token: token, environment: environment, gmailMode: mode, at: now)
        return true
    }

    /// What `pushAccount` does.
    private enum PushStep {
        /// `enablePush`, ending what was kept first.
        case enable(replacing: PushStore.Registration?)
        case renew(PushStore.Registration)
    }

    private enum PushOutcome {
        case done, failed, deviceRejected
    }

    /// Enables or renews an account's push and keeps what the engine answers. An account
    /// signed in before Nimbra asked for push is set aside until it is signed in again; a
    /// device the server forgot is registered again once.
    private func pushAccount(_ id: Account.ID, _ step: PushStep, server: PushServer, host: EngineHost) async -> PushOutcome {
        let target = PushTarget(server: server, gmailTopic: gmailTopic ?? "", hint: pushStore.hint(for: id))
        let work: @Sendable (any MailEngine) throws -> PushRegistration
        switch step {
        case .enable(let replacing):
            let existing = replacing?.engine
            work = { try $0.enablePush(accountId: id, target: target, existing: existing) }
        case .renew(let kept):
            let registration = kept.engine
            work = { try $0.renewPush(accountId: id, target: target, registration: registration) }
        }
        var answer: PushRegistration?
        for attempt in 0..<2 {
            do throws(MailError) {
                answer = try await host.call(work)
                break
            } catch .unknownDevice where attempt == 0 {
                guard let token = apnsToken ?? pushStore.device?.token,
                      await registerDevice(server, token: token, host: host, force: true) else { return .failed }
            } catch .deviceRejected {
                return .deviceRejected
            } catch .needsConsent {
                pushNeedsConsent.insert(id)
                return .failed
            } catch {
                // Offline, unsupported, a failed proof: the background refresh goes on;
                // tried again at the next sync.
                return .failed
            }
        }
        guard let answer else { return .failed }
        pushNeedsConsent.remove(id)
        var push = pushStore.account(id) ?? PushStore.AccountPush(hint: target.hint)
        push.registration = PushStore.Registration(answer)
        pushStore.setAccount(push, for: id)
        return .done
    }

    /// Stops an account's push. Kept when the server could not be told, to try again.
    private func stopPush(_ id: Account.ID, server: PushServer, registration: PushStore.Registration, host: EngineHost) async {
        let kept = registration.engine
        do throws(MailError) {
            try await host.call { try $0.disablePush(accountId: id, server: server, registration: kept) }
        } catch .offline {
            return
        } catch {
            // Refused for good (the account's sign-in is gone): nothing more to stop here;
            // the provider's side ends by itself within a week.
        }
        guard var push = pushStore.account(id) else { return }
        push.registration = nil
        pushStore.setAccount(push, for: id)
    }

    /// Writes what the extension reads: each pushed account by its hint, with its address,
    /// blocked senders and whether it notifies (`notifiesAccount`), and the notification
    /// preferences. One turned off whose push could not be stopped yet is silent there. Only
    /// when it changed.
    /// Disk and Keychain.
    func writePushSnapshot(_ preferences: Preferences? = nil) async {
        var pushed: [(account: Account, hint: String)] = []
        for account in allAccounts {
            if let push = pushStore.account(account.id), push.registration != nil { pushed.append((account, push.hint)) }
        }
        let ids = pushed.map(\.account.id)
        guard let (read, blocked, silent, sources) = await engine(work: { engine -> (Preferences, [String: [String]], Set<String>, [AvatarSource]) in
            let blocked = Dictionary(uniqueKeysWithValues: ids.map { ($0, (try? engine.blockedSenders(accountId: $0)) ?? []) })
            let silent = Set(ids.filter { !engine.notifiesAccount(accountId: $0) })
            return (preferences ?? engine.preferences(), blocked, silent, engine.avatarSources())
        }) else { return }
        var snapshot = PushSnapshot()
        snapshot.notifications = read.notifications && notificationPermission == .allowed
        snapshot.sound = read.notificationSound
        snapshot.soundName = notificationStore.soundName
        snapshot.pictureSources = sources.filter(\.enabled).map(\.id.snapshotID)
        for (account, hint) in pushed {
            snapshot.accounts[hint] = PushSnapshot.Account(
                accountID: account.id, address: account.email, blocked: blocked[account.id] ?? [],
                muted: silent.contains(account.id) || pushTellsTooMuch(account.id)
            )
        }
        let secrets = pushStore.secrets
        guard PushSnapshot.load(from: secrets) != snapshot else { return }
        snapshot.save(to: secrets)
    }

    // MARK: Nothing twice

    /// The new threads of a check, for an account whose push shows them: held back, and
    /// any held past the safety net shown by `showOverduePushMail`.
    func holdForPush(_ rows: [NimbraCore.ThreadRow], account: Account.ID) {
        let ledger = notificationLedger
        let waiting = PushOwnership.waiting(rows, account: account, now: clock.now()) { ledger.covers($0, mailAt: $1) }
        notificationStore.waitingForPush = PushOwnership.merge(notificationStore.waitingForPush, waiting)
    }

    /// The safety net: threads held back for a push that never showed them, ten minutes
    /// on, shown now while still unread in the inbox. Disk.
    func showOverduePushMail(_ preferences: Preferences) async {
        let (due, waiting) = PushOwnership.due(notificationStore.waitingForPush, now: clock.now())
        guard !due.isEmpty else { return }
        notificationStore.waitingForPush = waiting
        guard preferences.notifications, notificationPermission == .allowed else { return }
        for note in due where !isQuiet(note.account) && !notificationLedger.covers(note.id, mailAt: note.since) {
            let account = note.account
            guard let rows = await engine(for: account, work: { try $0.cachedThreads(accountId: account, mailbox: .inbox) }),
                  let row = rows.first(where: { $0.id == note.thread && $0.unread }) else { continue }
            let listed = MailNotification.thread(row, account: account, sound: preferences.notificationSound, soundName: notificationStore.soundName)
            await notifier.post(await withPicture(await withheldListed(listed)))
        }
    }
}
