import Foundation
import NimbraCore
import Observation

/// 10 · IMAP setup, step by step: the address and password; then Nimbra finds the servers
/// and checks the password on both; the servers typed in when they could not be found
/// (or the person chose to); and what went wrong, in words to act on.
///
/// An address with a JMAP server goes in over it: once the address is typed, `lookUpJmap`
/// asks for one. Fastmail's signs in with an API token, so the form takes a token; any
/// other server's (Stalwart's, say) with the password, or an API key where it makes them.
/// The person may still choose IMAP instead.
///
/// The Gmail form (`gmail`) is the same steps for a Gmail address with an app password, while
/// Google's sign-in is closed to new accounts: Gmail has no JMAP, and its servers are known.
@Observable
final class ImapSetup {
    enum Step: Equatable {
        /// The address and the password.
        case form
        /// The servers, typed in.
        case servers
    }

    /// What the notice row under the fields says.
    enum Notice: Equatable {
        /// Finding the servers and checking the password.
        case checking
        /// The servers were not found: they are typed in below.
        case notFound
        case failed(String)
        /// The password was not taken: it is the one to type again.
        case refused(PasswordRefusal)
        /// The address is Fastmail's: it signs in with an API token, not the password.
        case useToken
        /// A server's certificate is for another name, one that works: offered to use.
        case certificate(CertificateOffer)
        /// The JMAP server listed for the address is another organization's: asked about
        /// before the password is sent to it.
        case foreignHost(ForeignHost)
    }

    /// A name a server's certificate is for, whose server answers with it checked, as the
    /// Mac offers it: with a yes, it goes in that server's field and the account is checked
    /// again, its certificate as usual.
    struct CertificateOffer: Equatable, Identifiable {
        let incoming: Bool
        let name: String
        var id: String { "\(incoming) \(name)" }

        var message: String {
            MailError.certificateMessage(incoming: incoming, host: "", names: [], suggested: name)
        }
    }

    /// Another organization's server, listed for the address's domain by a record anyone
    /// between could have forged: the password goes there only with a yes.
    struct ForeignHost: Equatable, Identifiable {
        /// The address's own domain, and the server listed for it.
        let asked: String
        let name: String
        var id: String { name }

        var message: String {
            String(localized: "The JMAP server listed for \(asked) is \(name), which belongs to another organization. Someone may be posing as your provider to get your password. Continue with that server only if your provider gave it to you.")
        }
    }

    /// The offer waiting for a yes (the confirmation shown over the form).
    var confirming: CertificateOffer?
    /// The JMAP server waiting for a yes, and the one that got it.
    var confirmingHost: ForeignHost?
    private var agreedHost: String?

    var step = Step.form
    var notice: Notice?
    var email = ""
    var password = ""
    var incoming = ServerFields(.imap)
    var outgoing = ServerFields(.smtp)
    var username = ""
    /// The API token, for an address with a JMAP server.
    var token = ""
    /// The account was added: the sheet can close.
    var isDone = false
    /// The address's JMAP server, as `lookUpJmap` found it for `jmapEmail`.
    private(set) var jmap: JmapDiscovery?
    /// The address last asked about (trimmed, lowercased), found or not.
    private(set) var jmapEmail: String?
    /// The person chose IMAP over the JMAP server found.
    var usesPassword = false
    /// iCloud refused an iCloud+ custom domain under its own name: the servers step is open
    /// on an empty User name, for the account's iCloud address.
    private(set) var asksICloudAddress = false

    /// The Gmail form: an app password from the person's Google Account.
    let gmail: Bool

    init(gmail: Bool = false) {
        self.gmail = gmail
    }

    var isChecking: Bool { notice == .checking }

    /// The address goes in over its JMAP server: it has one and the person did not choose
    /// IMAP instead.
    var usesJmap: Bool {
        !gmail && step == .form && !usesPassword && jmap != nil && jmapEmail == Self.key(email)
    }

    /// The form takes an API token: the JMAP server is Fastmail's (any other takes the
    /// password).
    var usesToken: Bool { usesJmap && jmap?.fastmail == true }

    /// The JMAP server is another than Fastmail's: the password field signs in to it.
    var usesJmapPassword: Bool { usesJmap && jmap?.fastmail != true }

    /// The JMAP server found is Fastmail's: its token page is offered.
    var isFastmail: Bool { usesToken }

    var canSubmit: Bool {
        guard !isChecking, isEmailAddress(text: email.trimmingCharacters(in: .whitespaces)) else { return false }
        if usesToken { return !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !password.isEmpty else { return false }
        return step == .form || (incoming.isComplete && outgoing.isComplete)
    }

    /// Asks once per address whether it has a JMAP server, when the address is typed (it
    /// leaves the field). A changed address while it asks drops the answer. Network (none
    /// for Fastmail's own domains).
    func lookUpJmap(with app: AppModel) async {
        let key = Self.key(email)
        guard !gmail, key != jmapEmail, isEmailAddress(text: key) else { return }
        let found = await app.discoverJmap(email: key)
        guard Self.key(email) == key else { return }
        jmapEmail = key
        jmap = found
        if found != nil { usesPassword = false }
    }

    /// "Use a password instead": the address goes in over IMAP after all.
    func choosePassword() {
        usesPassword = true
        notice = nil
    }

    /// Back to the API token, for an address with a JMAP server.
    func chooseToken() {
        usesPassword = false
        notice = nil
    }

    /// Google's page for making an app password (it needs 2-Step Verification on).
    static let googleAppPasswords = URL(string: "https://myaccount.google.com/apppasswords")!

    /// Fastmail's API tokens page (Settings › Privacy & Security › API tokens).
    static let fastmailTokens = URL(string: "https://app.fastmail.com/settings/security/tokens")!

    private static func key(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Sign in: on the form, finds the servers first; with the servers typed in, uses them.
    /// An address with a JMAP server goes in with its token.
    func submit(with app: AppModel) async {
        guard canSubmit else { return }
        if !gmail, step == .form, !usesPassword, jmapEmail != Self.key(email) {
            // Signed in before the address was asked about: ask now, and if it has a JMAP
            // server, the form turns to its token rather than trying the password.
            notice = .checking
            await lookUpJmap(with: app)
            notice = nil
            if usesToken {
                notice = .useToken
                return
            }
        }
        notice = .checking
        if usesJmap, let jmap {
            if let host = jmap.foreignHost, host != agreedHost {
                let foreign = ForeignHost(asked: Self.domain(of: email), name: host)
                notice = .foreignHost(foreign)
                confirmingHost = foreign
                return
            }
            await addJmap(at: jmap, with: app)
            return
        }
        switch step {
        case .form:
            do throws(MailError) {
                switch try await app.discoverServers(email: email) {
                case .servers(let servers), .google(let servers):
                    fill(servers)
                    await add(servers, with: app)
                case .needsOAuth(let provider):
                    notice = .failed(Self.needsOAuth(provider))
                case .unknown:
                    suggestServers()
                    step = .servers
                    notice = .notFound
                }
            } catch {
                notice = Self.failure(error)
            }
        case .servers:
            await add(servers, with: app)
        }
    }

    /// Yes to another organization's JMAP server: the account is added there. Another server
    /// found later is asked about again.
    func useForeignHost(_ host: ForeignHost, with app: AppModel) async {
        confirmingHost = nil
        agreedHost = host.name
        await submit(with: app)
    }

    private static func domain(of email: String) -> String {
        let key = key(email)
        return key.lastIndex(of: "@").map { String(key[key.index(after: $0)...]) } ?? key
    }

    /// "Enter the servers yourself": the servers step, with what is known filled in.
    func enterServers() {
        usesPassword = true
        suggestServers()
        notice = nil
        step = .servers
    }

    /// Back from the servers to the address and password.
    func backToForm() {
        step = .form
        notice = nil
        asksICloudAddress = false
    }

    /// The servers as typed.
    var servers: MailServers {
        let address = email.trimmingCharacters(in: .whitespaces)
        let user = username.trimmingCharacters(in: .whitespaces)
        return MailServers(username: user.isEmpty ? address : user, imap: incoming.server, smtp: outgoing.server)
    }

    private func add(_ servers: MailServers, with app: AppModel) async {
        do throws(MailError) {
            try await app.addImapAccount(email: email, servers: servers, password: password)
            notice = nil
            isDone = true
        } catch {
            if Self.iCloudWantsItsAddress(error, email: email, username: servers.username) {
                // The servers step, filled in, with the User name emptied to type it.
                fill(servers)
                username = ""
                step = .servers
                asksICloudAddress = true
                notice = .refused(PasswordRefusal(Self.iCloudCustomDomain, help: error.appPasswordHelp))
            } else if case .certificateName(let incoming, _, _, let name?) = error {
                // The servers step, filled in, so the name offered shows where it goes.
                fill(servers)
                step = .servers
                let offer = CertificateOffer(incoming: incoming, name: name)
                notice = .certificate(offer)
                confirming = offer
            } else {
                notice = Self.failure(error)
            }
        }
    }

    /// Yes to the name offered: it goes in that server's field, and the account is checked
    /// again with it (its certificate checked under that name, as any other).
    func useCertificateName(_ offer: CertificateOffer, with app: AppModel) async {
        confirming = nil
        if offer.incoming { incoming.host = offer.name } else { outgoing.host = offer.name }
        step = .servers
        usesPassword = true
        notice = .checking
        await add(servers, with: app)
    }

    /// What a refused iCloud sign-in says for an address on the person's own domain.
    nonisolated static let iCloudCustomDomain = String(localized: "iCloud signs in an address on your own domain with your iCloud address, not this one. Type it as the User name below (it ends in @icloud.com, @me.com or @mac.com) and use an app-specific password from account.apple.com.")

    /// iCloud refused a sign-in for an iCloud+ custom domain (the address is not an iCloud
    /// one, though iCloud hosts its mail) under its own name: the address, or the part
    /// before its @. iCloud takes only the account's iCloud address there. With another
    /// name typed already, the password is what is wrong. As the Mac's `add_account.rs`.
    nonisolated static func iCloudWantsItsAddress(_ error: MailError, email: String, username: String) -> Bool {
        guard case .needsAppPassword(_, .apple) = error else { return false }
        let email = email.trimmingCharacters(in: .whitespaces).lowercased()
        let username = username.trimmingCharacters(in: .whitespaces).lowercased()
        guard let at = email.lastIndex(of: "@") else { return false }
        let local = String(email[..<at])
        let domain = String(email[email.index(after: at)...])
        let onICloud = ["icloud.com", "me.com", "mac.com"].contains(domain)
        return !onICloud && (username == email || username == local)
    }

    private func addJmap(at discovery: JmapDiscovery, with app: AppModel) async {
        let token = discovery.fastmail
        do throws(MailError) {
            if token {
                try await app.addJmapAccount(email: email, at: discovery, token: self.token)
            } else {
                try await app.addJmapPasswordAccount(email: email, at: discovery, password: password)
            }
            notice = nil
            isDone = true
        } catch {
            notice = switch (error, token) {
            case (.offline, true): .failed(Self.tokenMessage(error))
            case (_, true): .refused(PasswordRefusal(token: error))
            // The engine's words for a refused password say what to check.
            case (.invalid(let why), false): .refused(PasswordRefusal(why))
            case (_, false): Self.failure(error)
            }
        }
    }

    private func fill(_ servers: MailServers) {
        incoming = ServerFields(.imap, server: servers.imap)
        outgoing = ServerFields(.smtp, server: servers.smtp)
        username = servers.username
    }

    /// The domain's usual server names, shown as placeholders until typed over.
    private func suggestServers() {
        let domain = email.split(separator: "@").last.map(String.init) ?? ""
        incoming.suggestion = domain.isEmpty ? "" : "imap.\(domain)"
        outgoing.suggestion = domain.isEmpty ? "" : "smtp.\(domain)"
    }

    private static func failure(_ error: MailError) -> Notice {
        switch error {
        case .signedOut, .needsAppPassword: .refused(PasswordRefusal(error))
        default: .failed(message(error))
        }
    }

    /// What a failure means here: a password the server refused is a password to check.
    nonisolated static func message(_ error: MailError) -> String {
        switch error {
        case .signedOut:
            String(localized: "The server did not take that password. Check it, or use an app password.")
        case .needsAppPassword(_, .google):
            String(localized: "Use an app password from your Google Account, not your Google password.")
        case .needsAppPassword(_, .yahoo):
            String(localized: "Yahoo takes only an app password here, not your Yahoo password. Make one in Yahoo’s Account security settings and paste it in.")
        case .needsAppPassword(_, .aol):
            String(localized: "AOL takes only an app password here, not your AOL password. Make one in AOL’s Account security settings and paste it in.")
        case .needsAppPassword(_, .apple):
            String(localized: "iCloud takes only an app-specific password here, not your Apple Account password. Make one at account.apple.com, under Sign-In and Security, and paste it in.")
        case .offline:
            String(localized: "Nimbra could not reach the server. Check your connection and the server’s name.")
        default:
            error.message
        }
    }

    /// What a refused API token means: the server's reason when it gave one (the engine's
    /// words say what the token lacks), else to check it.
    nonisolated static func tokenMessage(_ error: MailError) -> String {
        switch error {
        case .signedOut, .needsAppPassword:
            String(localized: "The server did not take that API token. Check it, or make a new one.")
        case .offline:
            String(localized: "Nimbra could not reach the server. Check your connection and try again.")
        default:
            error.message
        }
    }

    private static func needsOAuth(_ provider: String) -> String {
        switch provider {
        case "Microsoft": String(localized: "This address signs in with Microsoft. Go back and choose Continue with Microsoft.")
        default: String(localized: "\(provider) only lets mail apps in through its own sign-in, which Nimbra does not have yet.")
        }
    }
}

/// One server as typed: its name, port and security.
nonisolated struct ServerFields: Equatable, Sendable {
    /// Which of the two servers it is, for its usual ports.
    nonisolated enum Role: Sendable {
        case imap, smtp

        func port(_ security: ServerSecurity) -> Int {
            switch (self, security) {
            case (.imap, .tls): 993
            case (.imap, .startTls): 143
            case (.smtp, .tls): 465
            case (.smtp, .startTls): 587
            }
        }
    }

    let role: Role
    var host = ""
    var port: Int
    /// Changing it moves the port along while it is still the usual one.
    var security: ServerSecurity {
        didSet {
            if port == role.port(oldValue) { port = role.port(security) }
        }
    }
    /// The usual name for it, shown until one is typed.
    var suggestion = ""

    init(_ role: Role, security: ServerSecurity = .tls) {
        self.role = role
        self.port = role.port(security)
        self.security = security
    }

    init(_ role: Role, server: MailServer) {
        self.role = role
        host = server.host
        port = Int(server.port)
        security = server.security
    }

    var isComplete: Bool {
        !resolvedHost.isEmpty && (1 ... 65535).contains(port)
    }

    /// The name typed, else the suggestion.
    private var resolvedHost: String {
        let typed = host.trimmingCharacters(in: .whitespaces)
        return typed.isEmpty ? suggestion : typed
    }

    var server: MailServer {
        MailServer(host: resolvedHost, port: UInt16(clamping: port), security: security)
    }
}
