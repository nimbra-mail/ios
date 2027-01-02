import Foundation
import NimbraCore

/// Opens a provider's sign-in page and waits for it to come back to `scheme`: the address
/// it came back to, or nil when the person closed it. `SignInSession.authenticator`
/// is the app's (`ASWebAuthenticationSession`); tests pass their own.
typealias WebAuthenticator = @MainActor (_ url: URL, _ scheme: String) async throws -> URL?

/// Accounts: listing them, the one shown, signing in with Google or Microsoft, adding one
/// with its own servers, the default and removing one.
extension AppModel {
    /// The account the inbox shows.
    var account: Account? { accounts.first { $0.id == accountID } }

    /// The engine's accounts and Spaces, and each account's mailboxes and counts as kept on
    /// the device. Keeps the account shown when it is still there, else shows the Space
    /// shown's default, else the default. `following`: the account shown in another Space
    /// (moved, or the launch's) shows that Space (`followShownAccount`). Accounts turned off
    /// are listed (`allAccounts`), and nothing of them is read.
    func reloadAccounts(following: Bool = true) async {
        // MARK: Notifications: the switches an earlier version kept itself.
        await moveMutedAccounts()
        let wasAlone = spaceAccounts.count < 2
        guard let (list, spaceState) = await engine(work: { ($0.accounts(), SpaceState(engine: $0)) }) else { return }
        allAccounts = list.map(Account.init)
        let before = (on: hasSpaces, space: activeSpace, ids: spaceAccountIDs)
        applySpaces(spaceState)
        if accountID == nil || !accounts.contains(where: { $0.id == accountID }) {
            accountID = spaceDefaultAccountID ?? spaceAccountIDs.first ?? (accounts.first(where: \.isDefault) ?? accounts.first)?.id
        }
        // MARK: Spaces
        if following { await followShownAccount(wasIn: before.ids) }
        // Only a change of Space, or of which accounts it has, drops every account's lists:
        // never a new order of the same accounts, and never without Spaces.
        if before.on || hasSpaces, before.space != activeSpace || Set(before.ids) != Set(spaceAccountIDs) {
            spaceChanged()
        }
        // A second account: the iPhone's inbox lists both until one is picked.
        if inboxFollowsMailboxes, wasAlone, spaceAccounts.count > 1 { showsEveryAccount = true }
        // One left: its own mailboxes and labels, as the bar has nothing left to choose from.
        if inboxFollowsMailboxes, spaceAccounts.count < 2, showsEveryAccount { showsEveryAccount = false }
        let ids = Set(accounts.map(\.id))
        // Every account's lists stay (a new order changes nothing in them), without the rows
        // of an account gone.
        listings = listings.filter { ids.contains($0.key.account) || $0.key.isEveryAccount }
        for key in Array(listings.keys) where key.isEveryAccount
            && listings[key]?.threads.contains(where: { !ids.contains($0.id.account) }) == true {
            listings[key]?.threads.removeAll { !ids.contains($0.id.account) }
        }
        signedOut.formIntersection(ids)
        for account in accounts {
            await loadMailboxes(account.id)
            await loadCategories(account.id)
            await loadCachedCounts(account.id)
        }
        // Once the categories they have are known.
        askForOlderMail(ofAdded: Set(spaceAccountIDs).subtracting(before.ids))
    }

    /// Shows another account's inbox: from the device at once, then up to date.
    func selectAccount(_ id: Account.ID) async {
        // Picked while the list of accounts to sign in to is up, the one shown too: its mail.
        reconnecting = []
        guard id != accountID, accounts.contains(where: { $0.id == id }) else { return }
        accountID = id
        await showInbox()
    }

    /// Settings › Composing › Send new messages from: the account a new message is from
    /// where no single account is shown (All inboxes, links from other apps), as on the Mac.
    func sendNewMessagesFrom(_ id: Account.ID) async {
        await engine(for: id, report: true) { try $0.setDefaultAccount(accountId: id) }
        await reloadAccounts()
    }

    /// Removes an account from this device: its sign-in, its stored mail and signatures.
    /// Nothing changes on the server. Back to Welcome after the last one.
    func removeAccount(_ id: Account.ID) async {
        // MARK: Push: stopped first, while the account's sign-in is still there.
        await stopPushBeforeRemoving(id)
        await stopSearchHub()
        guard await engine(for: id, report: true, work: { try $0.removeAccount(accountId: id) }) != nil else { return }
        accountPhotos[id] = nil
        chosenPictures.remove(id)
        photosNotAllowed.remove(id)
        accountStorage[id] = nil
        forgetMail(of: id)
        forgetFirstSync(id)
        setAttachesOwnKey(false, for: id)
        categories[id] = nil
        forgetHeldDrafts(of: id)
        forgetRecentSearches()
        forgetReadMail(of: id)
        await reloadAccounts()
        // MARK: Notifications: a check could have kept a cursor while this account was still listed.
        notificationStore.forget(id)
        await forgetPush(id)
        if accounts.isEmpty {
            // The engine forgot the cards with the last account: the switch goes off too.
            await systemContacts.reset()
            phase = .welcome
        } else {
            await showInbox()
        }
        // MARK: Widgets: nothing of its mail stays in them.
        forgetWidgetMail(of: id)
        await updateWidgets()
    }

    // MARK: Signing in

    /// Signs in with Google or Microsoft on the provider's own page, and adds the account
    /// (or signs `account` in again). Whether an account was added; a failure is in `alert`,
    /// and closing the page is not one. `fullAccess` asks Google for full mail access too
    /// (deleting for good needs it).
    @discardableResult
    func signIn(with provider: OAuthProvider, again account: Account.ID? = nil, fullAccess: Bool = false, authenticate: WebAuthenticator) async -> Bool {
        guard let host else { return false }
        guard let redirect = host.oauth.redirect(for: provider) else {
            alert = .notConfigured(provider)
            return false
        }
        isSigningIn = true
        defer { isSigningIn = false }

        let begun = await engine(for: account, report: true) { engine in
            switch provider {
            case .google: try engine.beginGoogleSignIn(redirectUri: redirect.uri, accountId: account, fullAccess: fullAccess)
            case .microsoft: try engine.beginMicrosoftSignIn(redirectUri: redirect.uri, accountId: account, hint: nil)
            }
        }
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

        let added = await engine(for: account, report: true) { engine in
            switch provider {
            case .google: try engine.finishGoogleSignIn(requestId: request.id, callbackUrl: callback.absoluteString)
            case .microsoft: try engine.finishMicrosoftSignIn(requestId: request.id, callbackUrl: callback.absoluteString)
            }
        }
        guard let added else { return false }
        reached(added.id)
        await accountAdded(Account(added))
        return true
    }

    /// Finds an address's servers: the well-known providers, then autoconfig and MX
    /// records. Network.
    func discoverServers(email: String) async throws(MailError) -> Discovery {
        guard let host else { throw .failed(String(localized: "Nimbra is still opening. Try again.")) }
        let email = email.trimmingCharacters(in: .whitespaces)
        return try await host.call { try $0.discoverServers(email: email) }
    }

    /// Adds an account with its own servers once both take the password. Network.
    func addImapAccount(email: String, servers: MailServers, password: String) async throws(MailError) {
        guard let host else { throw .failed(String(localized: "Nimbra is still opening. Try again.")) }
        let email = email.trimmingCharacters(in: .whitespaces)
        let added = try await host.call { try $0.addImapAccount(email: email, servers: servers, password: password) }
        isOffline = false
        await accountAdded(Account(added))
    }

    /// Signs in again an account with its own servers: a new password, checked with both
    /// servers. Nil when it took; else what to tell the person (a refused password keeps
    /// the old one). Network.
    func updateImapPassword(_ account: Account.ID, password: String) async -> PasswordRefusal? {
        guard let host else { return PasswordRefusal(String(localized: "Nimbra is still opening. Try again.")) }
        do throws(MailError) {
            _ = try await host.call { try $0.updateImapPassword(accountId: account, password: password) }
        } catch {
            if error == .offline { isOffline = true }
            // Its servers' names are kept with the account, so no other name can be used
            // here: which names the certificate is for.
            if case .certificateName(_, let server, let names, _) = error {
                return PasswordRefusal(MailError.certificateNames(host: server, names: names))
            }
            return PasswordRefusal(error)
        }
        reached(account)
        await refreshAll()
        return nil
    }

    /// Where an address's JMAP session is (Fastmail's, or the domain's own), nil when it has
    /// none or it could not be asked: then the address is added over IMAP. Network (none
    /// for Fastmail's own domains).
    func discoverJmap(email: String) async -> JmapDiscovery? {
        guard let host else { return nil }
        let email = email.trimmingCharacters(in: .whitespaces)
        return try? await host.call { try $0.discoverJmap(email: email) }
    }

    /// Adds a JMAP account once its server takes the API token. Network.
    func addJmapAccount(email: String, at discovery: JmapDiscovery, token: String) async throws(MailError) {
        guard let host else { throw .failed(String(localized: "Nimbra is still opening. Try again.")) }
        let email = email.trimmingCharacters(in: .whitespaces)
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let added = try await host.call { try $0.addJmapAccount(email: email, sessionUrl: discovery.sessionUrl, token: token) }
        isOffline = false
        await accountAdded(Account(added))
    }

    /// Adds a JMAP account on a server other than Fastmail's with its password (or an API
    /// key, where the server makes them). The password is kept as typed. Network.
    func addJmapPasswordAccount(email: String, at discovery: JmapDiscovery, password: String) async throws(MailError) {
        guard let host else { throw .failed(String(localized: "Nimbra is still opening. Try again.")) }
        let email = email.trimmingCharacters(in: .whitespaces)
        let added = try await host.call {
            try $0.addJmapPasswordAccount(email: email, sessionUrl: discovery.sessionUrl, password: password, login: nil)
        }
        isOffline = false
        await accountAdded(Account(added))
    }

    /// Signs in again a JMAP account with a new API token (Fastmail's), or its password or
    /// an API key (any other server's, kept as typed). Nil when it took; else what to tell
    /// the person (a refused one keeps the old one). Network.
    func updateJmapToken(_ account: Account.ID, token: String) async -> PasswordRefusal? {
        guard let host else { return PasswordRefusal(String(localized: "Nimbra is still opening. Try again.")) }
        let fastmail = accounts.first { $0.id == account }?.isFastmail ?? true
        let token = fastmail ? token.trimmingCharacters(in: .whitespacesAndNewlines) : token
        do throws(MailError) {
            _ = try await host.call { try $0.updateJmapToken(accountId: account, token: token) }
        } catch {
            if error == .offline { isOffline = true }
            return fastmail ? PasswordRefusal(token: error) : PasswordRefusal(error)
        }
        signedOut.remove(account)
        reached(account)
        await refreshAll()
        return nil
    }

    /// A new account (or one signed in again): listed, shown, and brought up to date.
    private func accountAdded(_ added: Account) async {
        signedOut.remove(added.id)
        // Another account than those listed to sign in to: its inbox shows, not their list.
        if !reconnecting.contains(added.id) { reconnecting = [] }
        // One turned off and then added again: it was asked for, so it is turned on.
        if added.isOff { await engine(for: added.id, report: true) { try $0.turnAccountOn(accountId: added.id) } }
        // Shown before the accounts are read again, so the Space shown stays the one it
        // joined (an account added while there are Spaces joins the Space shown).
        accountID = added.id
        await reloadAccounts()
        accountID = added.id
        phase = .signedIn
        await showInbox()
        // MARK: Push: a new sign-in asks for push's permissions too.
        pushNeedsConsent.remove(added.id)
        await syncPush(reenabling: [added.id])
    }
}

extension AppModel {
    /// The account shown, for a picker: choosing one shows its inbox.
    var shownAccountID: Account.ID? {
        get { accountID }
        set {
            guard let newValue else { return }
            Task { await selectAccount(newValue) }
        }
    }
}
