import Foundation
import NimbraCore

/// Keeping time: snoozes and send later due while Nimbra is in front, and the work a
/// background refresh does while it is not (iOS decides when a refresh runs, from the
/// earliest time asked for; a Gmail push also runs one, `AppModel+Push`).
extension AppModel {
    /// After every refresh in front: new mail notified, snoozes due brought back, the badge.
    func afterRefresh() async {
        await checkForNewMail(canAsk: true)
        await wakeDueSnoozes()
        // The inboxes were just brought up to date: what was read elsewhere stops showing.
        await withdrawReadNotifications()
        await updateBadge()
    }

    /// While Nimbra is in front: brings snoozes back and sends what is due at their time,
    /// looking again at the soonest deadline (at most a minute apart, so a snooze set
    /// meanwhile is not missed). Run it from the scene's `.task`; it ends when cancelled.
    func stayOnTime() async {
        guard phase == .signedIn else { return }
        await loadNotificationSettings()
        await scheduleSnoozeReturns()
        // MARK: Push: registered at launch, renewed on coming back when due.
        await startPush()
        // The deadline last looked at: one still there (a message that cannot go yet) is past,
        // and is tried again in a minute, not over and over.
        var tried: Date?
        while !Task.isCancelled {
            let deadline = await nextDeadline()
            let least: TimeInterval = deadline != nil && deadline == tried ? 60 : 1
            let wait = min(max(deadline.map { $0.timeIntervalSince(clock.now()) } ?? 60, least), 60)
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { break }
            if let deadline, deadline <= clock.now() {
                tried = deadline
                await wakeDueSnoozes()
                await catchUpOutbox()
                await updateBadge()
            }
        }
    }

    /// Going to the background: the badge, the returns and the next refresh asked for.
    func enteredBackground() async {
        await updateBadge()
        await scheduleSnoozeReturns()
        await scheduleBackgroundRefresh()
    }

    /// A background refresh: snoozes due, new mail, the outbox and send later, within
    /// `budget` (iOS gives about 30 seconds), then what changed written and the next one
    /// asked for. Whether the work finished in time.
    @discardableResult
    func runBackgroundRefresh(budget: Duration = BackgroundRefresh.budget) async -> Bool {
        do throws(MailError) { try await openEngine() } catch {
            PushLog.logger.notice("refresh: engine did not open")
            return false
        }
        if accounts.isEmpty { await reloadAccounts() }
        guard !accounts.isEmpty else {
            PushLog.logger.notice("refresh: no accounts")
            return true
        }
        await loadNotificationSettings()
        PushLog.logger.notice("refresh: start, \(self.accounts.count, privacy: .public) accounts, checking already \(self.isCheckingMail, privacy: .public)")
        let work = Task {
            await wakeDueSnoozes()
            guard !Task.isCancelled else { return }
            await checkForNewMail(canAsk: false)
            guard !Task.isCancelled else { return }
            await withdrawReadNotificationsInBackground()
            guard !Task.isCancelled else { return }
            // In front, the app says it itself.
            await catchUpOutbox(inBackground: !(isInFront && phase == .signedIn))
            guard !Task.isCancelled else { return }
            // MARK: Push: renewed when due.
            await syncPush()
        }
        let finished = await Self.finishes(work, within: budget)
        await updateBadge()
        await scheduleSnoozeReturns()
        await flush()
        await scheduleBackgroundRefresh()
        return finished
    }

    /// Asks iOS for the next refresh: at the soonest deadline, no later than the check
    /// interval. Disk.
    func scheduleBackgroundRefresh() async {
        guard !accounts.isEmpty else { return }
        let deadline = await nextDeadline()
        let interval = await engine { $0.checkIntervalSeconds() } ?? 300
        let earliest = BackgroundRefresh.earliest(now: clock.now(), deadlines: deadline.map { [$0] } ?? [], checkInterval: TimeInterval(interval))
        refreshScheduler.schedule(at: earliest)
    }

    /// The soonest snooze, send later or retry of every account, and the outbox's
    /// (Compose's `outboxDeadline`). Disk.
    func nextDeadline() async -> Date? {
        let ids = accounts.map(\.id)
        let soonest = await engine { engine in
            ids.compactMap { (try? engine.pendingWork(accountId: $0))?.nextDeadlineMs }.min()
        }
        let pending = soonest.flatMap { $0 }.map(Date.init(milliseconds:))
        return [pending, await outboxDeadline()].compactMap(\.self).min()
    }

    /// The longest a background or on-demand call waits for the network to come up when
    /// waking a resting radio.
    static let networkWakeWait: Duration = .seconds(10)

    /// Runs an engine call for `account` without reporting errors; when it fails with
    /// `.offline` (e.g. a resting radio in the background), wakes the network toward the
    /// account's server (up to `limit`) and tries once more. `failed` hears any other error,
    /// for a caller that shows it in place.
    func engineWakingNetwork<T: Sendable>(
        for account: Account.ID,
        within limit: Duration = AppModel.networkWakeWait,
        failed: ((MailError) -> Void)? = nil,
        work: @escaping @Sendable (any MailEngine) throws -> T
    ) async -> T? {
        guard let host else { return nil }
        do throws(MailError) {
            return try await host.call(work)
        } catch .offline {
            PushLog.logger.notice("engine: offline, waking the network")
            await wakeNetwork(for: account, within: limit)
            guard !Task.isCancelled else { return nil }
            return await engine(for: account, work: work)
        } catch {
            handle(error, account: account, report: false)
            failed?(error)
            return nil
        }
    }

    /// Waits for the network (woken toward `account`'s server), at most `limit`.
    func wakeNetwork(for account: Account.ID, within limit: Duration = AppModel.networkWakeWait) async {
        let hosts = serverHosts(of: [account])
        let wait = networkAvailable
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await wait(hosts) }
            group.addTask { try? await Task.sleep(for: limit) }
            await group.next()
            group.cancelAll()
        }
    }

    /// Whether `work` ends within `budget`. Cancels `work` if the budget expires so
    /// network waits and later steps stop, while any in-flight engine call finishes cleanly
    /// (`BlockingWork.run`).
    private static func finishes(_ work: Task<Void, Never>, within budget: Duration) async -> Bool {
        let race = Race()
        return await withCheckedContinuation { continuation in
            let timer = Task {
                try? await Task.sleep(for: budget)
                if race.finish(false, continuation) {
                    work.cancel()
                }
            }
            Task {
                await work.value
                if race.finish(true, continuation) {
                    timer.cancel()
                }
            }
        }
    }
}

/// The first of two answers wins.
private final class Race {
    private var done = false

    @discardableResult
    func finish(_ value: Bool, _ continuation: CheckedContinuation<Bool, Never>) -> Bool {
        guard !done else { return false }
        done = true
        continuation.resume(returning: value)
        return true
    }
}
