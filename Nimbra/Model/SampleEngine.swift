import Foundation
import NimbraCore
import Synchronization

/// An engine over `SampleData`, kept in memory: what the previews, the tests and the demo
/// launch (`-SignedIn YES`, for screenshots) run on. It answers like the real engine, so
/// the app takes the same path as with real mail, without a network, a Keychain or a file.
/// Signing in is not possible on it.
nonisolated final class SampleEngine: MailEngine {
    struct State {
        var accounts: [Account]
        var items: [SampleData.Item]
        var snoozed: [SnoozedThread] = []
        // MARK: Compose
        var drafts: [String: OutgoingMessage] = [:]
        var scheduled: [String: [ScheduledSend]] = [:]
        var waiting: [String: [OutgoingSend]] = [:]
        // MARK: Mailboxes
        /// Threads outside the inboxes (Drafts, Sent, Done), each in its mailbox.
        var filed: [SampleData.Filed] = []
        /// Each account's labels by name, in order.
        var labels: [String: [String]] = [:]
        var blocked: [String: [String]] = [:]
        // MARK: Gatekeeper
        var gatekeeper = SampleGatekeeper()
        // MARK: First sync
        /// The demo's first sync (`-FirstSync YES`): no inbox kept yet, until the first
        /// listing of one is done.
        var unlisted = false
        /// When that first listing ends, once one has started.
        var listedAt: Date?
    }

    let state: Mutex<State>
    /// The demo's offline state (`-Offline YES`): sends wait for the connection.
    let offline: Bool
    /// Accounts whose sign-in the demo has the server refuse (`-SettingsScreen signed-out`).
    private let signedOut: Set<String>
    // MARK: Settings
    /// Preferences and signatures (`SampleEngine+Settings`).
    let settings = Mutex(SampleSettings())
    // MARK: Templates
    /// The mail templates (`SampleEngine+Templates`).
    let templateBook: Mutex<TemplateBook>
    // MARK: Apple Contacts
    /// The cards handed over (`SampleEngine+SystemContacts`): none until Apple Contacts is on.
    let systemContacts = Mutex<[SystemContact]>([])
    // MARK: Account settings
    /// The folders picked for each account's jobs (`SampleEngine+Accounts`).
    let roles = Mutex<[String: [FolderRole: String]]>([:])
    // MARK: Spaces
    /// The Spaces (`SampleEngine+Spaces`): none unless the demo asks for them.
    let spaceBook = Mutex(SpaceBook())
    // MARK: Inbox categories and messages
    /// How each inbox is divided (`SampleEngine+Categories`), and what was done to single
    /// messages (`SampleEngine+Messages`).
    let categoryBook: Mutex<SampleCategories>
    let messageRows = Mutex(SampleMessages())
    // MARK: Signing and encrypting
    /// The keys and certificates (`SampleEngine+Security`).
    let keys: Mutex<SampleSecurity>

    /// How long the demo's first listing of the inbox takes (`-FirstSync YES`).
    static let firstSyncHold: TimeInterval = 8

    init(
        accounts: [Account] = SampleData.accounts, items: [SampleData.Item] = SampleData.mail(), offline: Bool = false, signedOut: Set<String> = [],
        firstSync: Bool = false, templates: [MailTemplate] = SampleData.templates
    ) {
        templateBook = Mutex(TemplateBook(templates))
        let ids = Set(accounts.map(\.id))
        state = Mutex(State(
            accounts: accounts, items: items,
            snoozed: SampleData.reminders().filter { ids.contains($0.accountId ?? "") },
            filed: SampleData.filed().filter { ids.contains($0.thread.id.account) },
            labels: SampleData.labels.filter { ids.contains($0.key) },
            blocked: SampleData.blocked.filter { ids.contains($0.key) },
            unlisted: firstSync
        ))
        categoryBook = Mutex(SampleCategories.chosen(for: accounts))
        self.offline = offline
        self.signedOut = signedOut
        keys = Mutex(SampleSecurity(accounts: accounts))
    }

    // MARK: Setup

    func flush() -> Bool { true }
    func checkIntervalSeconds() -> UInt32 { 300 }
    func changeWatch(accountId: String) throws -> any ChangeWatchProtocol { SampleWatch() }

    // MARK: Accounts

    func accounts() -> [NimbraCore.Account] {
        let accounts = state.withLock { $0.accounts.map(Self.core) }
        return spaceBook.withLock { book in accounts.map { book.placing($0) } }
    }

    func setDefaultAccount(accountId: String) throws {
        try state.withLock { state in
            guard state.accounts.contains(where: { $0.id == accountId }) else { throw Self.unknownAccount }
            for index in state.accounts.indices {
                state.accounts[index].isDefault = state.accounts[index].id == accountId
            }
        }
    }

    func setAccountNickname(accountId: String, nickname: String) throws {
        // As the engine keeps it: one line, no control characters, held to 64, trimmed.
        let line = String(nickname.filter { !$0.isNewline && !($0.unicodeScalars.first?.properties.generalCategory == .control) }.prefix(64))
            .trimmingCharacters(in: .whitespaces)
        try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { throw Self.unknownAccount }
            state.accounts[index].nickname = line
        }
    }

    func setAccountColor(accountId: String, color: String?) throws {
        let kept = color.flatMap(Self.paletteColor)
        try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { throw Self.unknownAccount }
            state.accounts[index].color = kept
        }
    }

    func removeAccount(accountId: String) throws {
        state.withLock { state in
            state.accounts.removeAll { $0.id == accountId }
            state.items.removeAll { $0.thread.id.account == accountId }
        }
    }

    func addAlias(accountId: String, address: String, name: String) throws {
        let address = address.trimmingCharacters(in: .whitespaces)
        try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { throw Self.unknownAccount }
            let account = state.accounts[index]
            guard Self.isAddress(address) else { throw NimbraError.Invalid(message: "That is not an email address.") }
            guard address.caseInsensitiveCompare(account.email) != .orderedSame else {
                throw NimbraError.Invalid(message: "That is this account’s own address.")
            }
            guard account.alias(address) == nil else { throw NimbraError.Invalid(message: "That address is already there.") }
            state.accounts[index].aliases.append(Account.Alias(address: address, name: name.trimmingCharacters(in: .whitespaces)))
        }
    }

    func removeAlias(accountId: String, address: String) throws {
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
            state.accounts[index].aliases.removeAll { $0.address.caseInsensitiveCompare(address) == .orderedSame }
        }
    }

    /// Gmail's signature for the address is one of the account's now: no longer offered.
    func tookGmailSignature(accountId: String, address: String, own: Bool) {
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
            if own { state.accounts[index].gmailSignature = false }
            for alias in state.accounts[index].aliases.indices
            where state.accounts[index].aliases[alias].address.caseInsensitiveCompare(address) == .orderedSame {
                state.accounts[index].aliases[alias].gmailSignature = false
            }
        }
    }

    /// The sample Gmail account lists its "Send mail as" addresses again, as Gmail would.
    func refreshAliases(accountId: String) throws -> [NimbraCore.Alias] {
        let account = try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { throw Self.unknownAccount }
            if state.accounts[index].kind == .gmail {
                let before = state.accounts[index].aliases
                let typed = before.filter { !$0.fromGmail }
                    .filter { typed in !SampleData.gmailAliases.contains { $0.address.caseInsensitiveCompare(typed.address) == .orderedSame } }
                // A Gmail signature taken in already stays taken.
                let listed = SampleData.gmailAliases.map { alias in
                    var alias = alias
                    if let kept = before.first(where: { $0.address == alias.address }) { alias.gmailSignature = alias.gmailSignature && kept.gmailSignature }
                    return alias
                }
                state.accounts[index].aliases = listed + typed
            }
            return state.accounts[index]
        }
        return Self.core(account).aliases
    }

    func beginGoogleSignIn(redirectUri: String, accountId: String?, fullAccess: Bool) throws -> SignInRequest {
        throw Self.noSignIn
    }

    func finishGoogleSignIn(requestId: String, callbackUrl: String) throws -> NimbraCore.Account {
        throw Self.noSignIn
    }

    func beginMicrosoftSignIn(redirectUri: String, accountId: String?, hint: String?) throws -> SignInRequest {
        throw Self.noSignIn
    }

    func finishMicrosoftSignIn(requestId: String, callbackUrl: String) throws -> NimbraCore.Account {
        throw Self.noSignIn
    }

    func cancelSignIn(requestId: String) {}

    func discoverServers(email: String) throws -> Discovery {
        if let known = knownServers(email: email) { return known }
        return .unknown
    }

    func addImapAccount(email: String, servers: MailServers, password: String) throws -> NimbraCore.Account {
        // What Gmail says to a Google account's own password, and Yahoo and AOL to any
        // password, for the demo's Google, Yahoo and AOL addresses.
        if let provider = Self.appPasswordProvider(knownServers(email: email)) {
            throw NimbraError.NeedsAppPassword(accountId: nil, provider: provider)
        }
        // A domain whose own server name is an alias for a hosting company's, as the
        // demo's `-ImapDemo certificate` types it: its certificate is for the company's names.
        if email.hasSuffix("@studio.example"), servers.imap.host != "box12.mailhost.net" {
            throw NimbraError.CertificateName(incoming: true, host: servers.imap.host, names: ["*.mailhost.net", "mailhost.net"], suggested: "box12.mailhost.net")
        }
        throw Self.noSignIn
    }

    /// The provider whose servers take only an app password, for a known address.
    private static func appPasswordProvider(_ discovery: Discovery?) -> AppPasswordProvider? {
        switch discovery {
        case .google?: return .google
        case .servers(let servers)?:
            switch servers.imap.host {
            case "imap.mail.yahoo.com": return .yahoo
            case "imap.aol.com": return .aol
            default: return nil
            }
        default: return nil
        }
    }

    func updateImapPassword(accountId: String, password: String) throws -> NimbraCore.Account {
        throw Self.noSignIn
    }

    /// Fastmail for its own domains, as the engine knows them without the network; no
    /// other address has a JMAP server in the sample mail.
    func discoverJmap(email: String) throws -> JmapDiscovery? {
        Self.isFastmailAddress(email) ? JmapDiscovery(sessionUrl: Self.fastmailSession, fastmail: true) : nil
    }

    /// An address on one of Fastmail's own domains, as the engine's `discover_jmap` lists them.
    static func isFastmailAddress(_ email: String) -> Bool {
        guard let at = email.lastIndex(of: "@") else { return false }
        var domain = email[email.index(after: at)...].trimmingCharacters(in: .whitespaces).lowercased()
        while domain.hasSuffix(".") { domain.removeLast() }
        return fastmailDomains.contains(domain)
    }

    private static let fastmailDomains: Set<String> = [
        "fastmail.com", "fastmail.fm", "fastmail.cn", "fastmail.co.uk", "fastmail.com.au", "fastmail.de",
        "fastmail.es", "fastmail.in", "fastmail.jp", "fastmail.net", "fastmail.nl", "fastmail.org",
        "fastmail.se", "fastmail.to", "fastmail.tw", "fastmail.uk", "fastmail.us", "messagingengine.com",
    ]

    func addJmapAccount(email: String, sessionUrl: String, token: String) throws -> NimbraCore.Account {
        throw Self.noSignIn
    }

    func addJmapPasswordAccount(email: String, sessionUrl: String, password: String, login: String?) throws -> NimbraCore.Account {
        throw Self.noSignIn
    }

    func updateJmapToken(accountId: String, token: String) throws -> NimbraCore.Account {
        throw Self.noSignIn
    }

    private static let fastmailSession = "https://api.fastmail.com/jmap/session"

    func moveAccount(accountId: String, to: UInt32) throws {
        try state.withLock { state in
            guard let from = state.accounts.firstIndex(where: { $0.id == accountId }) else { throw Self.unknownAccount }
            let account = state.accounts.remove(at: from)
            state.accounts.insert(account, at: min(Int(to), state.accounts.count))
        }
    }

    /// The sample accounts have no photo: their initials show.
    func keptAccountPhoto(accountId: String) throws -> Data? {
        _ = try account(accountId)
        return settings.withLock { $0.chosenPictures[accountId] } ?? SampleData.providerPhoto(accountId)
    }

    func accountPhoto(accountId: String) throws -> AccountPhoto {
        _ = try account(accountId)
        return SampleData.providerPhoto(accountId).map { .image(bytes: $0) } ?? .noPhoto
    }

    func setAccountPicture(accountId: String, bytes: Data) throws -> ImageKind {
        _ = try account(accountId)
        guard bytes.count <= 1_000_000, AvatarImage.decoded(bytes, pixels: 32) != nil else {
            throw NimbraError.Invalid(message: "That picture cannot be used. Choose a PNG, JPEG, GIF or WebP image.")
        }
        settings.withLock { $0.chosenPictures[accountId] = bytes }
        return .jpeg
    }

    func clearAccountPicture(accountId: String) throws {
        _ = try account(accountId)
        settings.withLock { $0.chosenPictures[accountId] = nil }
    }

    func chosenAccountPicture(accountId: String) throws -> Data? {
        _ = try account(accountId)
        return settings.withLock { $0.chosenPictures[accountId] }
    }

    /// As the engine decides: the user's own copy always, received mail only on `pass`.
    func ownPicture(address: String, held: MailHeld) -> OwnPicture? {
        let address = address.lowercased()
        guard let account = state.withLock({ $0.accounts.first { $0.email.lowercased() == address } }) else { return nil }
        if case .received(let authenticity) = held, authenticity != .pass { return nil }
        guard let bytes = try? keptAccountPhoto(accountId: account.id) else { return nil }
        return OwnPicture(accountId: account.id, bytes: bytes, kind: .png)
    }

    // MARK: Mailboxes

    func mailboxes(accountId: String) throws -> [MailboxEntry] {
        let account = try account(accountId)
        let gmail = account.kind == .gmail
        let categories = try splits(accountId)
        let split: [MailboxEntry] = categories.isEmpty ? [] : [MailboxEntry(mailbox: .inbox, section: .split, name: nil)]
            + categories.map { MailboxEntry(mailbox: $0.mailbox, section: .split, name: nil) }
        // As the engine lists them: an inbox that is not divided is here, and an account with
        // its own servers has no Important.
        let boxes: [Mailbox] = (categories.isEmpty ? [.inbox] : []) + (gmail ? [.starred, .important] : [.starred])
            + [.snoozed, .reminders, .drafts, .sent, .done, .allMail, .spam, .trash]
        let names = state.withLock { state in
            var names = state.labels[accountId] ?? []
            let used = (state.items.map(\.thread) + state.filed.map(\.thread))
                .filter { $0.id.account == accountId }
                .flatMap(\.labels)
            for name in used where !names.contains(name) { names.append(name) }
            return names
        }
        let colors = labelColors(accountId)
        return split
            + boxes.map { MailboxEntry(mailbox: $0, section: .mailboxes, name: nil) }
            + names.map { name in
                let id = Self.labelID(name)
                return MailboxEntry(mailbox: .label(id: id), section: .labels, name: name, color: colors[id])
            }
    }

    func threadSummaries(accountId: String, threadIds: [String]) throws -> [NimbraCore.ThreadRow?] {
        let isOfMessages = threadIds.contains(where: isMessageRow)
        let rows = try cachedThreads(accountId: accountId, mailbox: .allMail)
            + (isOfMessages ? messagesPage(accountId: accountId, mailbox: .allMail, page: nil, limit: 100).threads : [])
        return threadIds.map { id in rows.first { $0.id == id } }
    }

    func threadSummary(accountId: String, threadId: String) throws -> NimbraCore.ThreadRow {
        guard let row = try threadSummaries(accountId: accountId, threadIds: [threadId]).first ?? nil else { throw NimbraError.NotFound }
        return row
    }

    func cachedThreads(accountId: String, mailbox: Mailbox) throws -> [NimbraCore.ThreadRow] {
        _ = try account(accountId)
        let book = categoryBook.withLock { $0 }
        return state.withLock { state in
            if state.unlisted, Self.isInbox(mailbox) { return [] }
            let snoozed = Set(state.snoozed.map(\.threadId))
            let inboxes = state.items
                .filter { $0.thread.id.account == accountId && !snoozed.contains($0.thread.id.thread) }
            let filed = state.filed.filter { $0.thread.id.account == accountId }
            let threads: [MailThread] = switch mailbox {
            case .inbox: inboxes.map(\.thread)
            case .split, .priority, .other:
                inboxes.filter { item in SplitCategory(mailbox).map { book.isIn($0, item) } ?? false }.map(\.thread)
            case .starred: (inboxes.map(\.thread) + filed.map(\.thread)).filter(\.isStarred)
            case .important: inboxes.filter { $0.category == .primary }.map(\.thread)
            case .snoozed, .reminders:
                state.snoozed
                    .filter { $0.accountId == accountId && $0.onlyIfNoReply == (mailbox == .reminders) }
                    .compactMap { snooze in
                        (state.items.map(\.thread) + filed.map(\.thread)).first { $0.id.thread == snooze.threadId }
                    }
            case .allMail: inboxes.map(\.thread) + filed.filter { $0.mailbox != .drafts }.map(\.thread)
            case .label(let id):
                (inboxes.map(\.thread) + filed.map(\.thread)).filter { $0.labels.map(Self.labelID).contains(id) }
            default: filed.filter { $0.mailbox == mailbox }.map(\.thread)
            }
            let categories = Dictionary(state.items.map { ($0.thread.id, $0.category) }, uniquingKeysWith: { a, _ in a })
            let places = Dictionary(filed.map { ($0.thread.id, $0.mailbox) }, uniquingKeysWith: { a, _ in a })
            return threads
                .sorted { $0.date > $1.date }
                .map { Self.row(SampleData.Item(thread: $0, category: categories[$0.id] ?? nil), filedIn: places[$0.id]) }
        }
    }

    func refreshMailbox(accountId: String, mailbox: Mailbox) throws -> ThreadPage {
        if offline { throw NimbraError.Offline }
        if signedOut.contains(accountId) { throw NimbraError.SignedOut(accountId: accountId) }
        if Self.isInbox(mailbox) { holdFirstListing() }
        return ThreadPage(threads: try cachedThreads(accountId: accountId, mailbox: mailbox), nextPage: nil)
    }

    /// The inbox or one of its categories: what the demo's first sync has not kept yet.
    private static func isInbox(_ mailbox: Mailbox) -> Bool {
        mailbox == .inbox || SplitCategory(mailbox) != nil
    }

    /// The demo's first listing of the inbox (`-FirstSync YES`) takes `firstSyncHold`, as
    /// a large mailbox's first download would; every inbox is kept once it is done. Blocks
    /// the engine thread, as a slow server does.
    private func holdFirstListing() {
        let ends: Date? = state.withLock { state in
            guard state.unlisted else { return nil }
            if state.listedAt == nil { state.listedAt = Date().addingTimeInterval(Self.firstSyncHold) }
            return state.listedAt
        }
        guard let ends else { return }
        Thread.sleep(until: ends)
        state.withLock { $0.unlisted = false }
    }

    func loadMore(accountId: String, mailbox: Mailbox, page: String) throws -> ThreadPage {
        ThreadPage(threads: [], nextPage: nil)
    }

    /// The sample rows already say.
    func attachmentFlags(accountId: String, mailbox: Mailbox, threadIds: [String], newestMs: Int64) throws -> [Bool?] {
        threadIds.map { _ in nil }
    }

    func cachedCounts(accountId: String) throws -> [LabelCount] {
        _ = try account(accountId)
        let book = categoryBook.withLock { $0 }
        return state.withLock { state in
            let unread = state.items.filter { $0.thread.id.account == accountId && $0.thread.isUnread }
            let inbox = LabelCount(labelId: "INBOX", unread: UInt32(unread.count), total: UInt32(unread.count))
            let drafts = UInt32(state.filed.count { $0.thread.id.account == accountId && $0.mailbox == .drafts })
            let important = UInt32(unread.count { $0.category == .primary })
            let labels = (state.labels[accountId] ?? []).map { name in
                let count = UInt32(unread.count { $0.thread.labels.contains(name) })
                return LabelCount(labelId: Self.labelID(name), unread: count, total: count)
            }
            // A category's count is its labels' together: all of it on its first.
            return [inbox] + SplitCategory.categories.map { category in
                let count = UInt32(unread.count { book.isIn(category, $0) })
                return LabelCount(labelId: category.labelIDs[0], unread: count, total: count)
            } + [
                LabelCount(labelId: "DRAFT", unread: 0, total: drafts),
                LabelCount(labelId: "IMPORTANT", unread: important, total: important),
            ] + labels
        }
    }

    func counts(accountId: String, labelIds: [String]) throws -> [LabelCount] {
        try cachedCounts(accountId: accountId).filter { labelIds.contains($0.labelId) }
    }

    /// Every word in the sender, subject or text; a `with:` word, the address among who the
    /// mail is from, to or copied to; `from:` the sender, `subject:` a word of the subject.
    /// Sent and Done are searched too, Trash and Spam only with `in:anywhere`.
    func search(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage {
        let all = query.split(whereSeparator: \.isWhitespace).map(String.init)
        // `in:anywhere` (core 0.1.65): Trash and Spam too.
        let anywhere = all.contains { $0.lowercased() == "in:anywhere" }
        let words = all.filter { $0.lowercased() != "in:anywhere" }
        let people = words.compactMap { Self.addressWord($0, "with") }
        let senders = words.compactMap { Self.addressWord($0, "from") }
        let subjects = words.compactMap { Self.addressWord($0, "subject") }
        let others = words.filter { word in ["with", "from", "subject"].allSatisfy { Self.addressWord(word, $0) == nil } }
        let me = SampleData.accounts.first { $0.id == accountId }?.email.lowercased()
        let rows = state.withLock { state in
            let inboxes = state.items.map { (thread: $0.thread, category: $0.category, filedIn: Mailbox?.none) }
            let filed = state.filed
                .filter { $0.mailbox != .drafts && (anywhere || ($0.mailbox != .trash && $0.mailbox != .spam)) }
                .map { (thread: $0.thread, category: SplitCategory?.none, filedIn: Optional($0.mailbox)) }
            return (inboxes + filed).filter { found in
                let thread = found.thread
                guard thread.id.account == accountId, !words.isEmpty else { return false }
                // A filed thread has its row only: its sender (or in Sent, who it went to) and the user.
                let on = thread.messages.isEmpty ? [thread.sender].compactMap(\.self) : thread.messages.flatMap { [$0.from] + $0.to + $0.cc }
                let exchanged = Set(on.map { $0.email.lowercased() } + (me.map { [$0] } ?? []))
                let from = Set(thread.messages.isEmpty
                    ? (found.filedIn == .sent ? [] : [thread.sender?.email.lowercased() ?? ""])
                    : thread.messages.map { $0.from.email.lowercased() })
                let text = ([thread.subject, thread.snippet, thread.sender?.name ?? "", thread.sender?.email ?? ""]
                    + thread.messages.flatMap { [$0.from.name, $0.from.email, $0.body] })
                    .joined(separator: " ")
                return people.allSatisfy(exchanged.contains)
                    && senders.allSatisfy(from.contains)
                    && subjects.allSatisfy { thread.subject.localizedStandardContains($0) }
                    && others.allSatisfy { text.localizedStandardContains($0) }
            }
            .sorted { $0.thread.date > $1.thread.date }
            .map { Self.row(SampleData.Item(thread: $0.thread, category: $0.category), filedIn: $0.filedIn) }
        }
        return ThreadPage(threads: rows, nextPage: nil)
    }

    /// The value of a `name:` word (`with:`, `from:`, `subject:`), as the engine reads one:
    /// any case, quoted or not; an address in lower case.
    private static func addressWord(_ word: String, _ name: String) -> String? {
        guard let colon = word.firstIndex(of: ":"), word[..<colon].lowercased() == name else { return nil }
        let value = word[word.index(after: colon)...].trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        return name == "subject" ? value : value.lowercased()
    }

    // MARK: Mailboxes · labels, blocking, All inboxes

    func cachedAllInboxes() throws -> [NimbraCore.ThreadRow] {
        let accounts = listedInSpace(state.withLock { $0.accounts.filter { !$0.isOff } })
        return try accounts.flatMap { account in
            try cachedThreads(accountId: account.id, mailbox: .inbox).map { row in
                var row = row
                row.accountId = account.id
                return row
            }
        }
        .sorted { $0.timestampMs > $1.timestampMs }
    }

    func allInboxes(perAccount: UInt32) throws -> AllInboxesPage {
        holdFirstListing()
        let rows = try cachedAllInboxes()
        let unread = Dictionary(grouping: rows.filter(\.unread), by: { $0.accountId ?? "" })
        let accounts = listedInSpace(state.withLock { $0.accounts.filter { !$0.isOff } })
        return AllInboxesPage(
            threads: rows,
            unread: accounts.map { LabelCount(labelId: $0.id, unread: UInt32(unread[$0.id]?.count ?? 0), total: 0) },
            failedAccounts: 0
        )
    }

    func cachedEveryMailbox(mailbox: Mailbox) throws -> [NimbraCore.ThreadRow] {
        if case .label = mailbox { throw NimbraError.Invalid(message: "Labels are each account's own.") }
        let category = SplitCategory(mailbox)
        let accounts = listedInSpace(state.withLock { $0.accounts.filter { !$0.isOff } })
        return try accounts.flatMap { account -> [NimbraCore.ThreadRow] in
            // As the engine does: Important leaves out the accounts that are not Gmail, a
            // category the ones without it.
            if mailbox == .important, account.kind != .gmail { return [] }
            if let category, try !splits(account.id).contains(category) { return [] }
            return try cachedThreads(accountId: account.id, mailbox: mailbox).map { row in
                var row = row
                row.accountId = account.id
                return row
            }
        }
        .sorted { $0.timestampMs > $1.timestampMs }
    }

    func everyMailbox(mailbox: Mailbox, perAccount: UInt32) throws -> AllInboxesPage {
        if offline { throw NimbraError.Offline }
        let rows = try cachedEveryMailbox(mailbox: mailbox)
        let unread = Dictionary(grouping: rows.filter(\.unread), by: { $0.accountId ?? "" })
        let accounts = listedInSpace(state.withLock { $0.accounts.filter { !$0.isOff } })
        return AllInboxesPage(
            threads: rows,
            unread: accounts.map { LabelCount(labelId: $0.id, unread: UInt32(unread[$0.id]?.count ?? 0), total: 0) },
            failedAccounts: 0
        )
    }

    /// The sample senders publish no brand logo.
    func brandLogo(domain: String) throws -> Data? { nil }

    func labels(accountId: String) throws -> [NimbraCore.Label] {
        try mailboxes(accountId: accountId).compactMap { entry in
            guard case .label(let id) = entry.mailbox, let name = entry.name else { return nil }
            return NimbraCore.Label(id: id, name: name, color: entry.color)
        } + sharedLabels(accountId)
    }

    func createLabel(accountId: String, name: String) throws -> NimbraCore.Label {
        _ = try account(accountId)
        return state.withLock { state in
            var names = state.labels[accountId] ?? []
            if let known = names.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                return NimbraCore.Label(id: Self.labelID(known), name: known)
            }
            names.append(name)
            state.labels[accountId] = names
            return NimbraCore.Label(id: Self.labelID(name), name: name)
        }
    }

    func renameLabel(accountId: String, labelId: String, name: String) throws {
        try state.withLock { state in
            guard let old = state.labels[accountId]?.first(where: { Self.labelID($0) == labelId }) else { throw NimbraError.NotFound }
            // The labels inside it move along, as the engine moves them.
            state.labels[accountId] = state.labels[accountId]?.map { LabelTree.renamed($0, from: old, to: name) ?? $0 }
            Self.relabelAll(in: &state, account: accountId) { LabelTree.renamed($0, from: old, to: name) ?? $0 }
        }
    }

    func deleteLabel(accountId: String, labelId: String) throws {
        try state.withLock { state in
            guard let old = state.labels[accountId]?.first(where: { Self.labelID($0) == labelId }) else { throw NimbraError.NotFound }
            state.labels[accountId]?.removeAll { $0 == old }
            Self.relabelAll(in: &state, account: accountId) { $0 == old ? nil : $0 }
        }
    }

    func relabel(accountId: String, threadId: String, add: [String], remove: [String]) throws {
        if isMessageRow(threadId) { return try relabelMessage(threadId, in: accountId, add: add, remove: remove) }
        try state.withLock { state in
            let names = state.labels[accountId] ?? []
            let name = { (id: String) in names.first { Self.labelID($0) == id } }
            let change = { (thread: inout MailThread) in
                thread.labels.removeAll { remove.compactMap(name).contains($0) }
                for label in add.compactMap(name) where !thread.labels.contains(label) { thread.labels.append(label) }
            }
            let id = MailThread.ID(account: accountId, thread: threadId)
            if let index = state.items.firstIndex(where: { $0.thread.id == id }) {
                change(&state.items[index].thread)
            } else if let index = state.filed.firstIndex(where: { $0.thread.id == id }) {
                change(&state.filed[index].thread)
            } else if let index = state.gatekeeper.held.firstIndex(where: { $0.thread.id == id }) {
                change(&state.gatekeeper.held[index].thread)
            } else {
                throw NimbraError.NotFound
            }
        }
    }

    func moveToLabel(accountId: String, threadId: String, labelId: String, from: Mailbox) throws {
        if isMessageRow(threadId) {
            return try relabelMessage(threadId, in: accountId, add: [labelId], remove: ["INBOX"], movedTo: .label(id: labelId))
        }
        try relabel(accountId: accountId, threadId: threadId, add: [labelId], remove: [])
        if from == .inbox || from.isInboxLike {
            _ = try apply(accountId: accountId, threadId: threadId, action: .done)
        }
    }

    func blockSender(accountId: String, address: String, threadId: String?, from: Mailbox) throws {
        _ = try account(accountId)
        state.withLock { state in
            if !(state.labels[accountId] ?? []).contains(AppModel.blockedLabel) {
                state.labels[accountId, default: []].append(AppModel.blockedLabel)
            }
            if !(state.blocked[accountId] ?? []).contains(address) { state.blocked[accountId, default: []].append(address) }
        }
        // One message's row takes its conversation along, both ways.
        if let threadId = threadId.map(conversation(of:)) {
            try moveToLabel(accountId: accountId, threadId: threadId, labelId: Self.labelID(AppModel.blockedLabel), from: from)
        }
    }

    func unblockSender(accountId: String, address: String, threadId: String?) throws {
        state.withLock { $0.blocked[accountId]?.removeAll { $0.caseInsensitiveCompare(address) == .orderedSame } }
        if let threadId = threadId.map(conversation(of:)) {
            try relabel(accountId: accountId, threadId: threadId, add: [], remove: [Self.labelID(AppModel.blockedLabel)])
            _ = try apply(accountId: accountId, threadId: threadId, action: .moveToInbox)
        }
    }

    func blockedSenders(accountId: String) throws -> [String] {
        _ = try account(accountId)
        return state.withLock { $0.blocked[accountId] ?? [] }
    }

    func moveToInbox(accountId: String, threadId: String, from: Mailbox) throws -> ActionOutcome {
        try apply(accountId: accountId, threadId: threadId, action: .moveToInbox)
    }

    /// A filed thread back in its account's inbox (Move to inbox, Undo).
    private static func backToInbox(_ index: Int, in state: inout State) {
        let thread = state.filed.remove(at: index).thread
        let gmail = state.accounts.first { $0.id == thread.id.account }?.kind == .gmail
        state.items.append(SampleData.Item(thread: thread, category: gmail ? .primary : nil))
    }

    /// Renames (or with nil, takes off) a label on every thread of the account.
    private static func relabelAll(in state: inout State, account: String, _ rename: (String) -> String?) {
        for index in state.items.indices where state.items[index].thread.id.account == account {
            state.items[index].thread.labels = state.items[index].thread.labels.compactMap(rename)
        }
        for index in state.filed.indices where state.filed[index].thread.id.account == account {
            state.filed[index].thread.labels = state.filed[index].thread.labels.compactMap(rename)
        }
    }

    // MARK: Reading

    func cachedThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread? {
        try readThread(accountId: accountId, threadId: threadId)
    }

    func readThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread {
        try state.withLock { state in
            let id = MailThread.ID(account: accountId, thread: threadId)
            if let item = state.items.first(where: { $0.thread.id == id }) {
                return NimbraCore.MailThread(id: threadId, messages: item.thread.messages.map(Self.message))
            }
            // MARK: Gatekeeper
            if let held = state.gatekeeper.held.first(where: { $0.thread.id == id }) {
                return NimbraCore.MailThread(id: threadId, messages: held.thread.messages.map(Self.message))
            }
            // A filed thread (Drafts, Sent, Done) has its summary only: one message from it.
            guard let filed = state.filed.first(where: { $0.thread.id == id }) else { throw NimbraError.NotFound }
            let thread = filed.thread
            let mine = filed.mailbox == .drafts || filed.mailbox == .sent
            let other = thread.sender ?? SampleData.me
            var message = Message(
                from: mine ? SampleData.me : other, to: mine ? [other] : [SampleData.me], date: thread.date,
                body: thread.snippet.hasPrefix("You: ") ? String(thread.snippet.dropFirst(5)) : thread.snippet
            )
            message.isDraft = filed.mailbox == .drafts
            return NimbraCore.MailThread(id: threadId, messages: [Self.message(message)])
        }
    }

    /// The sample message with this Message-ID, in the accounts that are on, wherever it is.
    func findLinkedMessage(messageId: String) throws -> LinkedMessage? {
        let id = messageId.trimmingCharacters(in: CharacterSet(charactersIn: "<> "))
        return state.withLock { state in
            let on = Set(state.accounts.filter { !$0.isOff }.map(\.id))
            let threads = (state.items.map(\.thread) + state.filed.map(\.thread)).filter { on.contains($0.id.account) }
            let found = threads.first { thread in
                thread.messages.contains { $0.id.trimmingCharacters(in: CharacterSet(charactersIn: "<> ")) == id }
            }
            return found.map { LinkedMessage(accountId: $0.id.account, threadId: $0.id.thread) }
        }
    }

    // MARK: Reading (files, images, Preferences)

    /// A small PDF that says what it stands for, for any attachment; for a whole message
    /// (`originalAttachmentId`), a short one as it would arrive.
    func downloadAttachment(accountId: String, messageId: String, attachmentId: String) throws -> Data {
        if attachmentId.lowercased().hasSuffix(".ics") { return SampleFiles.ics(title: "Offsite dinner", at: .now) }
        guard attachmentId == Self.originalAttachmentId else { return SampleFiles.pdf(title: attachmentId) }
        let found = state.withLock { state in
            (state.items.map(\.thread) + state.filed.map(\.thread)).lazy.compactMap { thread in
                thread.messages.first { $0.id == messageId }.map { (subject: thread.subject, message: $0) }
            }.first
        }
        guard let (subject, message) = found else { throw NimbraError.NotFound }
        let headers = [
            "From: \(message.from.name) <\(message.from.email)>",
            "To: \(message.to.map(\.email).joined(separator: ", "))",
            "Subject: \(subject)",
            "Content-Type: text/plain; charset=utf-8",
        ]
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n" + message.body + "\r\n").utf8)
    }

    /// The attachment id that stands for a whole message as it arrived (the engine's
    /// `mail::ORIGINAL`).
    nonisolated static let originalAttachmentId = "nimbra-original"

    /// A message as an attachment, as the engine gives it to forward: an `.eml` named after
    /// the subject, its size unknown until it is downloaded.
    private static func original(_ message: Message, subject: String) -> AttachmentInfo {
        let name = subject.trimmingCharacters(in: .whitespaces)
        return AttachmentInfo(
            messageId: message.id, attachmentId: originalAttachmentId,
            name: "\(name.isEmpty ? "Message" : name).eml", mime: "message/rfc822", size: 0
        )
    }

    /// A picture drawn here: the sample mail never reaches the web.
    func fetchRemoteImage(url: String) throws -> Data {
        SampleFiles.picture()
    }

    func markReadAfterMs() -> UInt32? { 0 }


    // MARK: Actions

    func apply(accountId: String, threadId: String, action: ThreadAction) throws -> ActionOutcome {
        if isMessageRow(threadId) {
            try applyToMessage(threadId, in: accountId, action: action)
            return .done
        }
        return try state.withLock { state in
            let id = MailThread.ID(account: accountId, thread: threadId)
            if let index = state.items.firstIndex(where: { $0.thread.id == id }) {
                switch action {
                case .markRead: state.items[index].thread.isUnread = false
                case .markUnread: state.items[index].thread.isUnread = true
                case .star: state.items[index].thread.isStarred = true
                case .unstar: state.items[index].thread.isStarred = false
                case .done:
                    state.filed.append(SampleData.Filed(thread: state.items.remove(at: index).thread, mailbox: .done))
                case .trash:
                    state.filed.append(SampleData.Filed(thread: state.items.remove(at: index).thread, mailbox: .trash))
                case .spam:
                    state.filed.append(SampleData.Filed(thread: state.items.remove(at: index).thread, mailbox: .spam))
                case .moveToInbox, .untrash, .notSpam: break
                }
                return .done
            }
            // MARK: Gatekeeper
            if state.gatekeeper.apply(action, to: id, filing: { state.filed.append($0) }) { return .done }
            guard let index = state.filed.firstIndex(where: { $0.thread.id == id }) else { throw NimbraError.NotFound }
            switch action {
            case .markRead: state.filed[index].thread.isUnread = false
            case .markUnread: state.filed[index].thread.isUnread = true
            case .star: state.filed[index].thread.isStarred = true
            case .unstar: state.filed[index].thread.isStarred = false
            case .done: state.filed[index].mailbox = .done
            case .trash: state.filed[index].mailbox = .trash
            case .spam: state.filed[index].mailbox = .spam
            case .moveToInbox, .untrash, .notSpam: Self.backToInbox(index, in: &state)
            }
            return .done
        }
    }

    /// One thread at a time, as a server without batches does: a thread not there fails alone.
    func applyMany(accountId: String, threadIds: [String], action: ThreadAction) throws -> [ThreadOutcome] {
        threadIds.map { id in
            Self.outcome { _ = try apply(accountId: accountId, threadId: id, action: action) }
        }
    }

    func relabelMany(accountId: String, threadIds: [String], add: [String], remove: [String]) throws -> [ThreadOutcome] {
        threadIds.map { id in
            Self.outcome { try relabel(accountId: accountId, threadId: id, add: add, remove: remove) }
        }
    }

    /// One thread's outcome in a selection: done, or failed with the words shown for it.
    private static func outcome(_ work: () throws -> Void) -> ThreadOutcome {
        do {
            try work()
            return .done
        } catch {
            return .failed(reason: MailError(error).message)
        }
    }

    /// The sample mail's people are known already: nothing more to learn.
    func learnContacts(accountId: String) throws -> Bool { false }
    func contactScanPauseSeconds() -> UInt32 { 30 }

    func deleteThread(accountId: String, threadId: String) throws {
        if isMessageRow(threadId) { return try deleteMessage(threadId, in: accountId) }
        state.withLock { state in
            let id = MailThread.ID(account: accountId, thread: threadId)
            state.items.removeAll { $0.thread.id == id }
            state.filed.removeAll { $0.thread.id == id }
            state.snoozed.removeAll { $0.threadId == threadId && $0.accountId == accountId }
        }
    }

    /// Everything in the account's sample Trash or Spam, deleted; one message a thread.
    func emptyBin(accountId: String, bin: MessageBin) throws -> UInt32 {
        if offline { throw NimbraError.Offline }
        _ = try account(accountId)
        let mailbox: Mailbox = bin == .trash ? .trash : .spam
        return state.withLock { state in
            let before = state.filed.count
            state.filed.removeAll { $0.thread.id.account == accountId && $0.mailbox == mailbox }
            return UInt32(before - state.filed.count)
        }
    }

    func snooze(accountId: String, threadId: String, untilMs: Int64, onlyIfNoReply: Bool) throws {
        // One message's row puts its conversation away.
        let threadId = conversation(of: threadId)
        try state.withLock { state in
            let id = MailThread.ID(account: accountId, thread: threadId)
            guard let thread = state.items.first(where: { $0.thread.id == id })?.thread else { throw NimbraError.NotFound }
            state.snoozed.removeAll { $0.threadId == threadId }
            state.snoozed.append(SnoozedThread(
                threadId: threadId, accountId: accountId, untilMs: untilMs, onlyIfNoReply: onlyIfNoReply,
                subject: thread.subject, sender: thread.sender?.name ?? "", snippet: thread.snippet
            ))
            state.snoozed.sort { $0.untilMs < $1.untilMs }
        }
    }

    func snoozed(accountId: String) throws -> [SnoozedThread] {
        state.withLock { $0.snoozed.filter { $0.accountId == accountId } }
    }

    // MARK: Compose

    func startAnswer(accountId: String, threadId: String, kind: AnswerKind, dateText: String) throws -> DraftStart {
        // From one message's row, that message; else the conversation's latest.
        let index = isMessageRow(threadId) ? threadId.split(separator: ":").last.flatMap { Int($0) } : nil
        let threadId = conversation(of: threadId)
        let thread = try state.withLock { state in
            guard let item = (state.items + state.gatekeeper.held).first(where: { $0.thread.id == .init(account: accountId, thread: threadId) }) else {
                throw NimbraError.NotFound
            }
            return item.thread
        }
        let latest = index.map { thread.messages[$0] } ?? thread.latest
        let answering = try account(accountId)
        let own = answering.email
        // As the engine answers: reply-all keeps Cc, and on the account's own message
        // (where the To is who it went to) its Bcc.
        let isOwn = latest?.from.email == own
        let to: [String] = switch kind {
        case .reply: [latest?.from.email].compactMap(\.self)
        case .replyAll:
            ((isOwn ? [] : [latest?.from].compactMap(\.self)) + (latest?.to ?? [])).map(\.email).filter { $0 != own }
        case .forward, .forwardAsAttachment: []
        }
        let isForward = kind == .forward || kind == .forwardAsAttachment
        let cc = kind == .replyAll ? (latest?.cc ?? []).map(\.email).filter { $0 != own && !to.contains($0) } : []
        let bcc = kind == .replyAll && isOwn ? (latest?.bcc ?? []).map(\.email) : []
        let prefix = isForward ? "Fwd: " : "Re: "
        let subject = thread.subject.hasPrefix(prefix) ? thread.subject : prefix + thread.subject
        // As the engine does: as an attachment, the message itself (its files inside it)
        // and nothing quoted.
        let asAttachment = kind == .forwardAsAttachment ? latest.map { Self.original($0, subject: thread.subject) } : nil
        let quoted = asAttachment != nil ? nil : latest.map { "On \(dateText), \($0.from.name) wrote:\n\n" + $0.body }
        let kept = asAttachment.map { [$0] } ?? (isForward ? (latest.map(Self.message)?.attachments ?? []) : [])
        return DraftStart(
            subject: subject, to: to.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }, cc: cc, bcc: bcc,
            quoted: quoted, kept: kept,
            reply: isForward ? nil : latest.map { ReplyRef(threadId: threadId, messageId: $0.id) },
            signature: signatures(accountId: accountId).first(where: \.isDefault),
            from: Self.sentTo(latest, of: answering)
        )
    }

    /// A demo draft saved again updates its row in Drafts, as Gmail's preview does: the
    /// text with its quote run onto one line.
    func saveDraft(accountId: String, draftId: String?, message: OutgoingMessage) throws -> SavedDraft {
        let id = draftId ?? "sample-draft-\(UUID().uuidString)"
        state.withLock { state in
            state.drafts[id] = message
            if let index = state.filed.firstIndex(where: { $0.mailbox == .drafts && $0.thread.id.thread == id }) {
                state.filed[index].thread.snippet = message.body.split(whereSeparator: \.isNewline).joined(separator: " ")
                state.filed[index].thread.date = .now
            }
        }
        // A demo draft's thread is its id, and stays so across saves.
        return SavedDraft(id: id, messageId: id, threadId: id)
    }

    func deleteDraft(accountId: String, draftId: String) throws {
        state.withLock { _ = $0.drafts.removeValue(forKey: draftId) }
    }

    /// A demo draft as saved here, or as the demo starts it (`SampleData.draft`); its quote
    /// as text stays the demo's.
    func draftForThread(accountId: String, threadId: String) throws -> DraftMessage {
        let start = SampleData.draft(threadId)
        guard let message = state.withLock({ $0.drafts[threadId] }) else {
            guard let start else { throw NimbraError.NotFound }
            return start
        }
        return DraftMessage(
            id: threadId, threadId: threadId, to: message.to, cc: message.cc, bcc: message.bcc, subject: message.subject, body: message.body,
            quoted: start?.quoted, html: message.html, attachments: message.kept, reply: message.reply, from: message.from, protection: message.protection
        )
    }

    /// Saved while it is a sample draft or one saved here; else gone, deleted elsewhere
    /// (or sent there with `-DraftState sent`, for screenshots).
    func draftState(accountId: String, draftId: String, threadId: String?, savedAtMs: Int64) throws -> DraftState {
        if offline { throw NimbraError.Offline }
        let kept = state.withLock { state in
            state.drafts[draftId] != nil || state.filed.contains { $0.mailbox == .drafts && $0.thread.id.thread == draftId }
        }
        if kept { return .saved }
        return DemoLaunch.string("DraftState") == "sent" ? .sentElsewhere : .deleted
    }

    /// A demo draft's id is its thread's.
    func draft(accountId: String, draftId: String) throws -> DraftMessage {
        try draftForThread(accountId: accountId, threadId: draftId)
    }

    func suggestContacts(accountId: String, query: String, present: [String]) throws -> [NimbraCore.Person] {
        let people = [SampleData.jonah, SampleData.joana, SampleData.jordan, SampleData.mira, SampleData.ana, SampleData.elena]
        let own = Set(state.withLock { $0.accounts.map(\.email) })
        return people
            .filter { !own.contains($0.email) && !present.contains($0.email) }
            .filter { Self.matches($0.name, $0.email, query: query) }
            .map { NimbraCore.Person(name: $0.name, address: $0.email) }
    }

    // MARK: Sending

    func queueSend(accountId: String, message: OutgoingMessage, draftId: String?) throws -> OutgoingSend {
        _ = try account(accountId)
        guard !(message.to + message.cc + message.bcc).trimmingCharacters(in: .whitespaces).isEmpty else {
            throw NimbraError.Invalid(message: "Add someone to send it to.")
        }
        let offline = offline
        let at = Date.now.milliseconds + Int64(preferences().undoSendSeconds) * 1000
        return SampleSend(account: accountId, message: message, deliverAtMs: at) {
            Thread.sleep(forTimeInterval: 0.6)
            return offline ? .waitingForConnection : .sent
        }
    }

    func unsent(accountId: String) throws -> UnsentReport {
        UnsentReport(toSend: [], movedToDrafts: [])
    }

    func waitForConnection(send: OutgoingSend) {
        state.withLock { $0.waiting[send.accountId(), default: []].append(send) }
    }

    func catchUp(accountId: String) throws -> CatchUpResult {
        if offline { throw NimbraError.Offline }
        let sent = state.withLock { $0.waiting.removeValue(forKey: accountId)?.count ?? 0 }
        return CatchUpResult(changes: 0, sent: UInt32(sent), movedToDrafts: [], done: true)
    }

    func pendingWork(accountId: String) throws -> PendingWork {
        state.withLock { state in
            let waiting = state.waiting[accountId]?.count ?? 0
            let snoozed = state.snoozed.filter { $0.accountId == accountId }.map(\.untilMs).min()
            let next = [state.scheduled[accountId]?.map(\.atMs).min(), waiting > 0 ? Date.now.milliseconds + 15_000 : nil, snoozed]
                .compactMap(\.self).min()
            return PendingWork(queuedChanges: 0, waitingMessages: UInt32(waiting), nextDeadlineMs: next)
        }
    }

    func scheduleSend(accountId: String, message: OutgoingMessage, draftId: String?, atMs: Int64) throws -> ScheduledSend {
        let id = try saveDraft(accountId: accountId, draftId: draftId, message: message).id
        let item = ScheduledSend(draftId: id, atMs: atMs, subject: message.subject)
        state.withLock { state in
            // One time for each draft, as the engine keeps them.
            state.scheduled[accountId, default: []].removeAll { $0.draftId == id }
            state.scheduled[accountId, default: []].append(item)
        }
        return item
    }

    func scheduledSends(accountId: String) throws -> [ScheduledSend] {
        state.withLock { ($0.scheduled[accountId] ?? []).sorted { $0.atMs < $1.atMs } }
    }

    func cancelScheduled(accountId: String, draftId: String) throws {
        state.withLock { $0.scheduled[accountId]?.removeAll { $0.draftId == draftId } }
    }

    func sendDueWithReport(accountId: String) throws -> [ScheduledReport] {
        let now = Date.now.milliseconds
        return state.withLock { state in
            let due = (state.scheduled[accountId] ?? []).filter { $0.atMs <= now }
            state.scheduled[accountId]?.removeAll { $0.atMs <= now }
            return due.map { ScheduledReport(draftId: $0.draftId, subject: $0.subject, outcome: .sent(sentCopy: .providerManaged)) }
        }
    }

    /// The sample accounts keep no copies: their provider files them.
    func fileSentCopies(accountId: String) throws -> SentCopy? {
        nil
    }

    // MARK: Notifications

    func unsnooze(accountId: String, threadId: String) throws {
        let threadId = conversation(of: threadId)
        state.withLock { $0.snoozed.removeAll { $0.threadId == threadId && $0.accountId == accountId } }
    }

    func wakeDue(accountId: String) throws -> [SnoozedThread] {
        let now = Date.now.milliseconds
        return state.withLock { state in
            let due = state.snoozed.filter { $0.accountId == accountId && $0.untilMs <= now }
            state.snoozed.removeAll { $0.accountId == accountId && $0.untilMs <= now }
            return due
        }
    }

    /// The sample mail gets no new mail.
    func checkForChanges(accountId: String, cursor: String?) throws -> SyncResult {
        if signedOut.contains(accountId) { throw NimbraError.SignedOut(accountId: accountId) }
        // As the engine: a muted account, or one of a muted Space, notifies about nothing.
        let quiet = !notifiesAccount(accountId: accountId)
        return SyncResult(cursor: "sample", changedThreads: [], newUnreadInbox: [], named: [], moreNew: 0, notify: !quiet, expired: false)
    }

    func badgeCount() throws -> UInt32 {
        // As the engine: an account off or muted, or of a Space muted or kept off it, does not count.
        let counted = Set(accounts().filter { account in !account.off && !account.muted && spaceBook.withLock { $0.counts(account.id) } }.map(\.id))
        let elsewhere = preferences().badgeAllFolders
            ? settings.withLock { $0.unreadElsewhere.filter { counted.contains($0.key) }.values.reduce(0, +) } : 0
        return state.withLock { state in UInt32(state.items.count { $0.thread.isUnread && counted.contains($0.thread.id.account) }) } + elsewhere
    }

    /// The sample's own folders and labels hold `SampleData.unreadElsewhere` unread
    /// conversations outside the inbox; kept for the badge.
    func countUnreadElsewhere(accountId: String) throws -> UInt32 {
        if offline { throw NimbraError.Offline }
        _ = try account(accountId)
        let count = SampleData.unreadElsewhere[accountId] ?? 0
        settings.withLock { $0.unreadElsewhere[accountId] = count }
        return count
    }

    // MARK: Converting

    /// The account, to open: one turned off is refused, as the engine refuses it.
    private func account(_ id: String) throws -> Account {
        guard let account = state.withLock({ $0.accounts.first { $0.id == id } }) else { throw Self.unknownAccount }
        guard !account.isOff else { throw NimbraError.Invalid(message: "This account is turned off. Turn it on in Settings to use it.") }
        return account
    }

    /// Changes an account's settings (`SampleEngine+Accounts`).
    func change<T: Sendable>(_ id: String, _ change: (inout Account, _ others: [Account]) throws -> T) throws -> T {
        try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == id }) else { throw Self.unknownAccount }
            let others = state.accounts.filter { $0.id != id }
            return try change(&state.accounts[index], others)
        }
    }

    /// The account turned off was the default: the first one on is.
    func moveDefault() {
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: \.isDefault), state.accounts[index].isOff,
                  let on = state.accounts.firstIndex(where: { !$0.isOff }) else { return }
            state.accounts[index].isDefault = false
            state.accounts[on].isDefault = true
        }
    }

    static let unknownAccount = NimbraError.Invalid(message: "There is no such account here.")
    private static let noSignIn = NimbraError.Failed(message: "The sample mail has no sign-in.")

    static func labelID(_ name: String) -> String { "Label_\(name)" }

    private static func core(_ account: Account) -> NimbraCore.Account {
        let kind: AccountKind = switch account.kind {
        case .gmail: .gmail
        case .microsoft: .microsoft
        case .imap: .imap
        case .jmap: .jmap
        }
        return NimbraCore.Account(
            id: account.id, email: account.email, kind: kind, isDefault: account.isDefault,
            aliases: account.aliases.map {
                NimbraCore.Alias(
                    address: $0.address, name: $0.name, fromGmail: $0.fromGmail, fromServer: $0.fromServer, relay: $0.relay,
                    replyTo: $0.replyTo, gmailDefault: $0.gmailDefault, gmailSignature: $0.gmailSignature, unaligned: $0.unaligned
                )
            },
            fastmail: account.isFastmail,
            jmapPassword: false,
            replyTo: account.replyTo,
            gmailSignature: account.gmailSignature,
            nickname: account.nickname,
            color: account.color,
            off: account.isOff,
            muted: account.isMuted,
            alwaysBcc: account.alwaysBcc,
            sharedMailboxes: account.sharedMailboxes
        )
    }

    /// A plain address, roughly as the engine checks one: a name, an @ and a domain with a dot.
    private static func isAddress(_ text: String) -> Bool {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".") && !parts[1].hasSuffix(".")
            && !text.contains(where: \.isWhitespace)
    }

    /// The address an answer starts from, as the engine picks it: the account's own address
    /// or alias the message went to (To, then Cc), or that it came from; else its own.
    private static func sentTo(_ message: Message?, of account: Account) -> String {
        let addresses = message.map { [$0.from] + $0.to + $0.cc }?.map(\.email) ?? []
        for address in addresses {
            if let alias = account.alias(address) { return alias.address }
        }
        return account.email
    }

    /// A thread's row; `filedIn` is the mailbox a filed thread is in (out of the inbox),
    /// whose label it has instead of INBOX, as the engine's rows do.
    static func row(_ item: SampleData.Item, filedIn: Mailbox? = nil) -> NimbraCore.ThreadRow {
        let thread = item.thread
        let place = filedIn.map { Self.systemLabel($0) } ?? "INBOX"
        let mine = filedIn == .sent || filedIn == .drafts
        let people = Self.people(thread, mine: mine)
        let labels = [place].compactMap(\.self) + (item.category.map { [$0.labelIDs[0]] } ?? []) + thread.labels.map(labelID)
        return NimbraCore.ThreadRow(
            id: thread.id.thread, accountId: nil, sender: thread.sender?.name ?? "", senderAddress: thread.sender?.email,
            subject: thread.subject,
            snippet: thread.snippet, timestampMs: thread.date.milliseconds, messageCount: UInt32(thread.messageCount),
            unread: thread.isUnread, starred: thread.isStarred, labels: labels,
            participants: thread.participants.map(\.firstName).joined(separator: ", "), loaded: true,
            brandDomain: nil, authenticity: SampleData.authenticity(of: thread.sender),
            hasAttachments: thread.messages.contains { !$0.attachments.isEmpty },
            draft: thread.messages.last?.isDraft ?? thread.isDraft, senders: people.senders, recipients: people.recipients
        )
    }

    /// Who a row can name, as the engine's says: who wrote, newest first, and who the latest
    /// went to. `mine`: the user's own (Sent, Drafts), whose sample names who it is to.
    private static func people(_ thread: MailThread, mine: Bool) -> (senders: [NimbraCore.Person], recipients: [NimbraCore.Person]) {
        func distinct(_ people: [Person]) -> [NimbraCore.Person] {
            var seen = Set<String>()
            let once = people.filter { seen.insert($0.email.lowercased()).inserted }
            return once.map { NimbraCore.Person(name: $0.name, address: $0.email) }
        }
        let named = thread.sender.map { [$0] } ?? []
        guard let latest = thread.messages.last else {
            return mine ? (distinct([SampleData.me]), distinct(named)) : (distinct(named), distinct([SampleData.me]))
        }
        return (distinct(thread.messages.reversed().map(\.from)), distinct(latest.recipients))
    }

    /// The label the engine gives a thread in a mailbox out of the inbox (none for Done).
    private static func systemLabel(_ mailbox: Mailbox) -> String? {
        switch mailbox {
        case .sent: "SENT"
        case .drafts: "DRAFT"
        case .trash: "TRASH"
        case .spam: "SPAM"
        default: nil
        }
    }

    private static func message(_ message: Message) -> MailMessage {
        let person = { (p: Person) in NimbraCore.Person(name: p.name, address: p.email) }
        return MailMessage(
            key: message.id, from: person(message.from), to: message.to.map(person), cc: message.cc.map(person), bcc: message.bcc.map(person),
            replyTo: message.replyTo.map(person),
            sender: message.from.name, address: message.from.email, others: message.recipients.map(\.email),
            messageId: message.id, timestampMs: message.date.milliseconds, snippet: message.preview,
            blocks: message.blocks, text: message.body, html: message.html,
            attachments: message.attachments.map {
                AttachmentInfo(messageId: message.id, attachmentId: $0.name, name: $0.name, mime: $0.mime,
                               size: UInt64($0.size.converted(to: .bytes).value))
            },
            unsubscribe: message.unsubscribe,
            authenticity: SampleData.authenticity(of: message.from),
            // What the user wrote is the account's own copy (its Sent or Drafts).
            ownCopy: SampleData.accounts.contains { $0.email.lowercased() == message.from.email.lowercased() },
            bin: message.bin, unread: message.unread,
            security: message.security, protectedSubject: message.protectedSubject, draft: message.isDraft
        )
    }
}

/// The sample mail never changes on its own: a wait lasts its whole interval.
private nonisolated final class SampleWatch: ChangeWatchProtocol {
    private let cancelled = Atomic(false)

    func cancel() { cancelled.store(true, ordering: .relaxed) }

    func wait(seconds: UInt32) -> WatchOutcome {
        let end = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < end {
            if cancelled.load(ordering: .relaxed) { return .cancelled }
            Thread.sleep(forTimeInterval: 0.25)
        }
        return .timedOut
    }
}
