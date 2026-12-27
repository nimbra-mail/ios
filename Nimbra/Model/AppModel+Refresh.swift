import Foundation
import NimbraCore

/// Staying current while the app is in front: everything at once on launch and on coming
/// back, then again whenever the server says something changed (`ChangeWatch`: IMAP IDLE,
/// Gmail's live updates) or the check interval from Preferences passes, and soon after a
/// check that found the app offline. In the background it is `BackgroundRefresh`.
extension AppModel {
    /// Brings every account's inbox and counts up to date, side by side. Network.
    func refreshAll() async {
        guard phase == .signedIn else { return }
        // Each account's own (its counts, what notifies); merged, the Inbox tab's after.
        let merged = inboxKey.flatMap { $0.isEveryAccount ? $0 : nil }
        let keys = accounts.map { account in
            account.id == accountID && merged == nil ? inboxKey : ListingKey(account: account.id, mailbox: .inbox)
        }.compactMap(\.self)
        await withDiscardingTaskGroup { group in
            for key in keys {
                // Messages are fetched for the list shown only: nothing keeps the others'.
                let behind = key != inboxKey && listsMessages(key.mailbox)
                group.addTask {
                    if behind { await self.refreshBehindMessages(key) } else { await self.refresh(key) }
                }
            }
        }
        if let merged {
            await refreshEvery(merged.mailbox)
        } else if listings[.allInboxes] != nil {
            // All inboxes, listed beside the account's inbox (the iPad's sidebar): its Inbox
            // zero shows no list to pull, so it is kept up to date here.
            await refreshEvery(.inbox)
        }
        if let accountID { await loadSnoozed(accountID) }
        await loadWaitingMail()
        // What came in, kept before it is opened.
        readInboxAhead()
        // MARK: Notifications
        await afterRefresh()
        // Looking for what is new also finds who waits.
        await loadWaitingMail()
        // MARK: Filters: what arrived while Nimbra was closed, once the lists are up to date.
        startFilterSweep()
    }

    /// Refreshes now, then each time the account shown says it changed or the interval
    /// passes, until the task is cancelled (the app leaves the foreground, another
    /// account is shown). Run it from the scene's `.task`.
    func stayCurrent() async {
        guard phase == .signedIn else { return }
        await refreshAll()
        // One watch for the run: it keeps its connection between waits.
        var watch: (any ChangeWatchProtocol)?
        if let account = accountID {
            watch = await engine(for: account, work: { try $0.changeWatch(accountId: account) })
        }
        var offlineTries = 0
        while !Task.isCancelled {
            if isOffline {
                // Back in front, iOS can take a moment to give the app its network again,
                // and a check that fails then must not leave it "offline" for a whole
                // interval: once the network is there, try again soon, then less often.
                await networkAvailable(serverHosts(of: accounts.map(\.id)))
                try? await clock.sleep(Self.offlineWaits[min(offlineTries, Self.offlineWaits.count - 1)])
                offlineTries += 1
            } else {
                offlineTries = 0
                await waitForChange(on: watch)
            }
            guard !Task.isCancelled else { break }
            await refreshAll()
            // Still failing after two tries with the network there: say so.
            if isOffline, offlineTries >= 2 { isOfflineConfirmed = true }
            // A watch that could not connect while offline connects once the app is back.
            if watch == nil, !isOffline, let account = accountID {
                watch = await engine(for: account, work: { try $0.changeWatch(accountId: account) })
            }
        }
        watch?.cancel()
    }

    /// Follows whether the device has a network, until the task is cancelled. Run it
    /// from the root view's `.task`.
    func followNetwork() async {
        for await available in NetworkPath.updates() {
            hasNetwork = available
        }
    }

    /// The waits between tries while offline, once the network is there.
    static let offlineWaits: [Duration] = [.seconds(2), .seconds(5), .seconds(10), .seconds(20), .seconds(30)]

    /// Waits for the server to say something changed, at most the check interval; without
    /// a watch (offline, or it could not connect), just the interval.
    private func waitForChange(on watch: (any ChangeWatchProtocol)?) async {
        let seconds = await engine { $0.checkIntervalSeconds() } ?? 300
        guard let watch else {
            try? await Task.sleep(for: .seconds(Int(seconds)))
            return
        }
        // The wait blocks an engine thread; cancelling the task ends it within a moment.
        let outcome = await withTaskCancellationHandler {
            await engine { _ in watch.wait(seconds: seconds) }
        } onCancel: {
            watch.cancel()
        }
        if outcome == .cancelled, !Task.isCancelled {
            // The watch ended on its own: wait out the interval instead.
            try? await Task.sleep(for: .seconds(Int(seconds)))
        }
    }

    /// The app went to the background: write what waits to be written, while iOS still
    /// gives the app a few seconds.
    func flush() async {
        await host?.flush()
    }
}
