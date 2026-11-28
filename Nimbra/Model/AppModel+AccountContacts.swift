import Foundation
import NimbraCore

/// Each account's own contacts (Settings › Contacts): where they stand, the switch,
/// connecting them (the provider's sign-in, or an app password for a CardDAV server), and
/// syncing them. A sync runs on an engine thread, one per account at a time: forced after
/// a sign-in, a permission, a switch turned on and a pull to refresh; unforced when the app
/// comes to the front, when the engine waits 15 minutes between syncs by itself. They feed
/// suggestions, People in Search and the Account contacts source of senders' pictures.
extension AppModel {
    // MARK: Status

    /// Reads where every account's contacts stand. Disk.
    func loadContactsStatuses() async {
        let ids = accounts.map(\.id)
        guard let read = await engine(work: { engine in
            ids.compactMap { id in try? engine.contactsStatus(accountId: id) }
        }) else { return }
        let listed = Set(accounts.map(\.id))
        for status in read where listed.contains(status.accountId) && contactsSyncs[status.accountId] == nil {
            contactsStatuses[status.accountId] = status
        }
        contactsStatuses = contactsStatuses.filter { listed.contains($0.key) }
    }

    /// The row Settings › Contacts shows for the account, once its status is read.
    func contactsRow(_ account: Account) -> ContactsRow? {
        contactsStatuses[account.id].map { ContactsRow($0, email: account.email) }
    }

    /// Some account's contacts are on (Settings' Contacts row).
    var hasContactsOn: Bool {
        contactsStatuses.values.contains { $0.enabled && $0.state != .off }
    }

    // MARK: The switch

    /// Turns the account's contacts on or off, shown at once. Off forgets them (the engine
    /// stops a sync that runs, and the pictures from them go); on syncs them now. Refused,
    /// the switch goes back and the alert says why.
    func setContactsEnabled(_ id: Account.ID, _ isOn: Bool) async {
        guard let before = contactsStatuses[id], before.enabled != isOn || (isOn && before.state == .off) else { return }
        var shown = before
        shown.enabled = isOn
        shown.state = isOn ? .waiting : .off
        if !isOn {
            shown.contacts = 0
            shown.lastSyncedMs = nil
            forgetContactsSync(id)
        }
        contactsStatuses[id] = shown
        guard let kept = await engine(for: id, report: true, work: { try $0.setContactsEnabled(accountId: id, enabled: isOn) }) else {
            contactsStatuses[id] = before
            return
        }
        guard accounts.contains(where: { $0.id == id }) else { return }
        contactsStatuses[id] = kept
        if isOn {
            startContactsSync(id, force: true)
        } else {
            people = []
            pictures.contactsForgotten()
        }
    }

    // MARK: Syncing

    /// Syncs every account whose contacts are on, side by side: when the app comes to the
    /// front (unforced), or a pull to refresh (forced). Returns once they are done.
    func syncAllContacts(force: Bool) async {
        guard phase == .signedIn else { return }
        await loadContactsStatuses()
        let syncs = accounts
            .filter { contactsStatuses[$0.id]?.enabled == true && !signedOut.contains($0.id) }
            .map { startContactsSync($0.id, force: force) }
        for sync in syncs { await sync.value }
    }

    /// Syncs the account's contacts now: Retry, after a failure.
    func retryContacts(_ id: Account.ID) async {
        await startContactsSync(id, force: true).value
    }

    /// Starts the account's sync, or hands back the one already running.
    @discardableResult
    func startContactsSync(_ id: Account.ID, force: Bool) -> Task<Void, Never> {
        if let running = contactsSyncs[id] { return running.task }
        let token = UUID()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.syncContacts(id, force: force, token: token)
            if self.contactsSyncs[id]?.id == token { self.contactsSyncs[id] = nil }
        }
        contactsSyncs[id] = (id: token, task: task)
        return task
    }

    private func syncContacts(_ id: Account.ID, force: Bool, token: UUID) async {
        let before = contactsStatuses[id]
        if force, var shown = before, shown.enabled, Self.syncsWhenAsked(shown.state) {
            // Shown at once; the engine's count comes with its answer.
            shown.state = .syncing(done: 0)
            contactsStatuses[id] = shown
        }
        let synced = await engine(for: id) { try $0.syncContacts(accountId: id, force: force) }
        guard contactsSyncs[id]?.id == token, accounts.contains(where: { $0.id == id }) else { return }
        guard let synced else {
            // Offline or refused: the engine's own state comes back.
            if let kept = await engine(for: id, work: { try $0.contactsStatus(accountId: id) }), contactsSyncs[id]?.id == token {
                contactsStatuses[id] = kept
            }
            return
        }
        contactsStatuses[id] = synced
        if synced.lastSyncedMs != before?.lastSyncedMs || synced.contacts != before?.contacts {
            pictures.contactsSynced()
        }
    }

    /// A state a forced sync goes ahead from. The others wait on the person (connecting,
    /// signing in) or the provider (rate limited), or never sync (off, not available).
    private nonisolated static func syncsWhenAsked(_ state: ContactsState) -> Bool {
        switch state {
        case .waiting, .synced, .syncing, .failed: true
        case .off, .needsPermission, .needsAppPassword, .notAvailable, .rateLimited, .signedOut: false
        }
    }

    /// Stops the account's sync: its answer is not shown, and the engine stops at its next
    /// page.
    func forgetContactsSync(_ id: Account.ID) {
        guard let running = contactsSyncs.removeValue(forKey: id) else { return }
        running.task.cancel()
        Task { await engine { $0.cancelContactsSync(accountId: id) } }
    }

    /// The account is being removed: its sync stops before it goes, and what the app
    /// shows of its contacts goes with it (the engine forgets them).
    func removeContacts(_ id: Account.ID) async {
        if let running = contactsSyncs.removeValue(forKey: id) {
            running.task.cancel()
            await engine { $0.cancelContactsSync(accountId: id) }
        }
        contactsStatuses[id] = nil
    }

    // MARK: Connecting

    /// Connects Google's or Microsoft's contacts on the provider's own page (for an address
    /// added with an app password, a sign-in for its contacts and photo alone), then syncs
    /// them and asks again for the account's photo. Whether they were connected; a failure
    /// is in `alert`, and closing the page is not one.
    @discardableResult
    func connectContacts(_ id: Account.ID, authenticate: WebAuthenticator) async -> Bool {
        guard let host, let provider = contactsStatuses[id]?.provider.signInProvider else { return false }
        guard let redirect = host.oauth.redirect(for: provider) else {
            alert = .notConfigured(provider)
            return false
        }
        isSigningIn = true
        defer { isSigningIn = false }

        let begun = await engine(for: id, report: true) { try $0.beginContactsPermission(accountId: id, redirectUri: redirect.uri) }
        guard let request = begun, let url = URL(string: request.url) else { return false }

        let callback: URL?
        do {
            callback = try await authenticate(url, redirect.scheme)
        } catch {
            callback = nil
            alert = .failed(String(localized: "The sign-in page could not open. Try again."))
        }
        guard let callback else {
            await engine { $0.cancelSignIn(requestId: request.id) }
            return false
        }

        let finished = await engine(for: id, report: true) {
            try $0.finishContactsPermission(requestId: request.id, callbackUrl: callback.absoluteString)
        }
        guard let finished, accounts.contains(where: { $0.id == id }) else { return false }
        reached(id)
        contactsStatuses[id] = finished
        guard finished.state != .needsPermission else {
            // The page came back without access to contacts ticked.
            alert = .failed(String(localized: "Contacts weren’t allowed. Connect again and allow access to your contacts."))
            return false
        }
        startContactsSync(id, force: true)
        await askAccountPhoto(id)
        return true
    }

    /// Connects a CardDAV server that wants an app password for contacts: kept in the
    /// Keychain apart from the mail's, then a sync checks it, shown as syncing at once. Nil
    /// when it was taken; else what to tell the person.
    func connectContacts(_ id: Account.ID, appPassword: String) async -> String? {
        guard let host else { return String(localized: "Nimbra is still opening. Try again.") }
        let password = appPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !password.isEmpty else { return nil }
        do throws(MailError) {
            let kept = try await host.call { try $0.setCarddavPassword(accountId: id, password: password) }
            var shown = kept
            shown.state = .syncing(done: 0)
            contactsStatuses[id] = shown
        } catch {
            handle(error, account: id, report: false)
            return error.message
        }
        await startContactsSync(id, force: true).value
        guard contactsStatuses[id]?.state != .needsAppPassword else {
            return String(localized: "The server didn’t take that password. Check it and try again.")
        }
        return nil
    }

    // MARK: Search

    /// The people to offer for what is typed in Search: the accounts' contacts first, then
    /// the people they write with. None for a search of its own (`from:`). Disk.
    func findPeople(_ query: String) async {
        guard PersonSearch.offersPeople(for: query) else {
            people = []
            return
        }
        let query = query.trimmingCharacters(in: .whitespaces)
        let found = await engine { $0.searchPeople(query: query, limit: 4) } ?? []
        guard !Task.isCancelled else { return }
        people = found
    }

    /// What Search runs for a person picked from People: their mail, from, to or copied to
    /// them, the same on every account. Nil for an address that cannot be searched for.
    /// Memory.
    func searchQuery(for person: FoundPerson) async -> String? {
        let address = person.address
        guard let query = await engine(work: { $0.peopleSearchQuery(address: address) }) else { return nil }
        return query
    }
}
