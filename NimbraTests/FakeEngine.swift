import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// An engine the tests set up: accounts, rows by mailbox, counts, and failures to throw.
/// It records every call that changes something.
nonisolated final class FakeEngine: MailEngine {
    struct State {
        var accounts: [NimbraCore.Account] = []
        var cached: [ListingKey: [NimbraCore.ThreadRow]] = [:]
        /// What `refreshMailbox` brings (then kept as cached).
        var fresh: [ListingKey: ThreadPage] = [:]
        var more: [ListingKey: ThreadPage] = [:]
        var counts: [String: [LabelCount]] = [:]
        var discovery: Discovery = .unknown
        /// A failure for the next call of a method, by its name ("apply", "refreshMailbox").
        var failures: [String: NimbraError] = [:]
        var calls: [String] = []
        var added: NimbraCore.Account?
        // MARK: Compose
        /// Preferences' undo time, which `queueSend` holds for.
        var undoSendSeconds: UInt32 {
            get { preferences.undoSendSeconds }
            set { preferences.undoSendSeconds = newValue }
        }
        var signatures: [String: [SignatureInfo]] = [:]
        var start: DraftStart?
        var draft: DraftMessage?
        var contacts: [NimbraCore.Person] = []
        /// Steps `learnContacts` has left, by account (none: nothing to learn).
        var contactSteps: [String: Int] = [:]
        var savedDrafts: [OutgoingMessage] = []
        // MARK: Sending
        /// What `deliver` says, in turn; `.sent` once they run out.
        var outcomes: [SendOutcome] = []
        var sends: [SampleSend] = []
        var unsent = UnsentReport(toSend: [], movedToDrafts: [])
        var waiting: [String: Int] = [:]
        var catchUp = CatchUpResult(changes: 0, sent: 0, movedToDrafts: [], done: true)
        var scheduled: [ScheduledSend] = []
        /// The time `queueSend` holds from (ms since 1970).
        var now: Int64 = 1_800_000_000_000
        // MARK: Reading
        /// What `readThread` brings, by thread id; else one plain message.
        var threads: [String: NimbraCore.MailThread] = [:]
        /// What `cachedThread` has, by thread id.
        var kept: [String: NimbraCore.MailThread] = [:]
        var markReadAfterMs: UInt32? = 0
        /// What `apply` answers when it does not fail.
        var outcome: ActionOutcome = .done
        var files: [String: Data] = [:]
        // MARK: Notifications
        var preferences = Fixture.preferences
        /// Snoozes by account, soonest first.
        var snoozed: [String: [SnoozedThread]] = [:]
        /// What `wakeDue` brings back, by account (then out of `snoozed`).
        var due: [String: [SnoozedThread]] = [:]
        /// Reminders `wakeDue` drops without bringing them back: somebody replied.
        var answered: Set<String> = []
        /// What `checkForChanges` answers, by account; the cursor it is given is recorded.
        var changes: [String: SyncResult] = [:]
        var badge: UInt32 = 0
        var deadlines: [String: Int64] = [:]
        /// How long `checkForChanges` takes (a slow server).
        var checkDelay: TimeInterval = 0
        // MARK: Mailboxes
        /// Each account's labels (the Mailboxes' labels section), by id and name.
        var labels: [String: [NimbraCore.Label]] = [:]
        var blocked: [String: [String]] = [:]
        var allInboxes: [NimbraCore.ThreadRow] = []
        /// Every account's other mailboxes (Starred, Sent…), by mailbox.
        var every: [Mailbox: [NimbraCore.ThreadRow]] = [:]
        /// Each account's kept profile photo, and what `accountPhoto` answers.
        var keptPhotos: [String: Data] = [:]
        var photos: [String: AccountPhoto] = [:]
        /// Brand logos by domain.
        var logos: [String: Data] = [:]
        /// `clearKeptMail` ran.
        var cleared = false
        // MARK: Sender pictures
        var avatarSources = SampleData.avatarSources
        /// What `senderPicture` finds, and what `cachedSenderPictures` has kept, by address.
        var pictures: [String: SenderPicture] = [:]
        var keptPictures: [String: SenderPicture] = [:]
        /// Every `senderPicture` asked, in order.
        var pictureRequests: [SenderPictureRequest] = []
        /// Holds each `senderPicture` until signalled, once it said it started.
        var pictureGate: DispatchSemaphore?
        var pictureStarted: AsyncStream<String>.Continuation?
        var picturesAsking = 0
        var mostPicturesAsking = 0
        // MARK: Apple contacts
        /// The cards last handed over.
        var systemContacts: [SystemContact] = []
        // MARK: Account contacts
        /// Each account's contacts; an account not set here is on and waiting.
        var contactsStatuses: [String: ContactsStatus] = [:]
        /// The state `syncContacts` leaves an account in (else synced, with `syncedCount`).
        var syncStates: [String: ContactsState] = [:]
        var syncedCount: UInt32 = 12
        /// The account `beginContactsPermission` started for, and the state
        /// `finishContactsPermission` leaves it in.
        var permissionAccount: String?
        var permissionState: ContactsState = .waiting
        /// The app password a CardDAV server takes; `setCarddavPassword` keeps what it is given.
        var acceptedPassword: String?
        var carddavPasswords: [String: String] = [:]
        var people: [FoundPerson] = []
    }

    let state = Mutex(State())

    init(accounts: [NimbraCore.Account] = []) {
        state.withLock { $0.accounts = accounts }
    }

    var calls: [String] { state.withLock { $0.calls } }

    func fail(_ method: String, with error: NimbraError) {
        state.withLock { $0.failures[method] = error }
    }

    private func record(_ call: String, _ method: String) throws {
        try state.withLock { state in
            state.calls.append(call)
            if let error = state.failures.removeValue(forKey: method) { throw error }
        }
    }

    // MARK: Setup

    func flush() -> Bool { true }
    func checkIntervalSeconds() -> UInt32 { 60 }
    func changeWatch(accountId: String) throws -> any ChangeWatchProtocol {
        throw NimbraError.Offline
    }

    // MARK: Accounts

    func accounts() -> [NimbraCore.Account] { state.withLock { $0.accounts } }

    func setDefaultAccount(accountId: String) throws {
        try record("setDefault \(accountId)", "setDefaultAccount")
        state.withLock { state in
            for index in state.accounts.indices { state.accounts[index].isDefault = state.accounts[index].id == accountId }
        }
    }

    func removeAccount(accountId: String) throws {
        try record("remove \(accountId)", "removeAccount")
        state.withLock { $0.accounts.removeAll { $0.id == accountId } }
    }

    func moveAccount(accountId: String, to: UInt32) throws {
        try record("moveAccount \(accountId) \(to)", "moveAccount")
        try state.withLock { state in
            guard let from = state.accounts.firstIndex(where: { $0.id == accountId }) else {
                throw NimbraError.Invalid(message: "There is no such account.")
            }
            let account = state.accounts.remove(at: from)
            state.accounts.insert(account, at: min(Int(to), state.accounts.count))
        }
    }

    func keptAccountPhoto(accountId: String) throws -> Data? {
        state.withLock { $0.keptPhotos[accountId] }
    }

    func accountPhoto(accountId: String) throws -> AccountPhoto {
        try record("accountPhoto \(accountId)", "accountPhoto")
        return state.withLock { state in
            let photo = state.photos[accountId] ?? .noPhoto
            // Kept as answered, as the engine keeps it.
            switch photo {
            case .image(let bytes), .unchecked(let bytes): state.keptPhotos[accountId] = bytes
            case .noPhoto: state.keptPhotos[accountId] = nil
            case .notAllowed: break
            }
            return photo
        }
    }

    func beginGoogleSignIn(redirectUri: String, accountId: String?, fullAccess: Bool) throws -> SignInRequest {
        try record("beginGoogle \(redirectUri)" + (fullAccess ? " full" : ""), "beginGoogleSignIn")
        return SignInRequest(id: "request-1", url: "https://accounts.google.com/o/oauth2/v2/auth?state=s")
    }

    func finishGoogleSignIn(requestId: String, callbackUrl: String) throws -> NimbraCore.Account {
        try record("finishGoogle \(requestId) \(callbackUrl)", "finishGoogleSignIn")
        return keepAdded(kind: .gmail)
    }

    func beginMicrosoftSignIn(redirectUri: String, accountId: String?, hint: String?) throws -> SignInRequest {
        try record("beginMicrosoft \(redirectUri)", "beginMicrosoftSignIn")
        return SignInRequest(id: "request-2", url: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize")
    }

    func finishMicrosoftSignIn(requestId: String, callbackUrl: String) throws -> NimbraCore.Account {
        try record("finishMicrosoft \(requestId)", "finishMicrosoftSignIn")
        return keepAdded(kind: .microsoft)
    }

    func cancelSignIn(requestId: String) {
        state.withLock { $0.calls.append("cancel \(requestId)") }
    }

    func discoverServers(email: String) throws -> Discovery {
        try record("discover \(email)", "discoverServers")
        return state.withLock { $0.discovery }
    }

    func addImapAccount(email: String, servers: MailServers, password: String) throws -> NimbraCore.Account {
        try record("addImap \(email) \(servers.imap.host):\(servers.imap.port) \(servers.smtp.host):\(servers.smtp.port) \(servers.username)", "addImapAccount")
        return keepAdded(kind: .imap, email: email)
    }

    func updateImapPassword(accountId: String, password: String) throws -> NimbraCore.Account {
        try record("updateImapPassword \(accountId)", "updateImapPassword")
        guard let account = state.withLock({ $0.accounts.first { $0.id == accountId } }) else { throw NimbraError.NotFound }
        return account
    }

    private func keepAdded(kind: AccountKind, email: String = "new@example.com") -> NimbraCore.Account {
        let account = NimbraCore.Account(id: "added", email: email, kind: kind, isDefault: false)
        state.withLock { $0.accounts.append(account) }
        return account
    }

    // MARK: Mailboxes

    func mailboxes(accountId: String) throws -> [MailboxEntry] {
        let kind = state.withLock { $0.accounts.first { $0.id == accountId }?.kind }
        guard let kind else { throw NimbraError.Invalid(message: "no such account") }
        let split = kind == .gmail
            ? [MailboxEntry(mailbox: .inbox, section: .split, name: nil)]
                + SplitCategory.allCases.map { MailboxEntry(mailbox: $0.mailbox, section: .split, name: nil) }
            : []
        let labels = state.withLock { $0.labels[accountId, default: Self.travel] }
        return split + [MailboxEntry(mailbox: .starred, section: .mailboxes, name: nil)]
            + labels.map { MailboxEntry(mailbox: .label(id: $0.id), section: .labels, name: $0.name) }
    }

    func cachedThreads(accountId: String, mailbox: Mailbox) throws -> [NimbraCore.ThreadRow] {
        state.withLock { $0.cached[ListingKey(account: accountId, mailbox: mailbox)] ?? [] }
    }

    func refreshMailbox(accountId: String, mailbox: Mailbox) throws -> ThreadPage {
        let key = ListingKey(account: accountId, mailbox: mailbox)
        try record("refresh \(accountId)", "refreshMailbox")
        return state.withLock { state in
            let page = state.fresh[key] ?? ThreadPage(threads: state.cached[key] ?? [], nextPage: nil)
            state.cached[key] = page.threads
            return page
        }
    }

    func loadMore(accountId: String, mailbox: Mailbox, page: String) throws -> ThreadPage {
        try record("loadMore \(page)", "loadMore")
        return state.withLock { $0.more[ListingKey(account: accountId, mailbox: mailbox)] ?? ThreadPage(threads: [], nextPage: nil) }
    }

    func cachedCounts(accountId: String) throws -> [LabelCount] {
        state.withLock { $0.counts[accountId] ?? [] }
    }

    func counts(accountId: String, labelIds: [String]) throws -> [LabelCount] {
        try record("counts \(accountId)", "counts")
        return try cachedCounts(accountId: accountId)
    }

    func search(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage {
        try record("search \(query)", "search")
        return ThreadPage(threads: [], nextPage: nil)
    }

    // MARK: Reading

    func cachedThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread? {
        state.withLock { $0.kept[threadId] }
    }

    func readThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread {
        try record("read \(threadId)", "readThread")
        if let thread = state.withLock({ $0.threads[threadId] }) { return thread }
        let message = MailMessage(
            from: NimbraCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: "<m1@example.com>",
            timestampMs: 1_800_000_000_000, snippet: "Friday?", blocks: [], text: "Friday at noon?", html: nil,
            attachments: [], unsubscribe: nil, authenticity: .unknown
        )
        return NimbraCore.MailThread(id: threadId, messages: [message])
    }

    // MARK: Actions

    func apply(accountId: String, threadId: String, action: ThreadAction) throws -> ActionOutcome {
        try record("apply \(threadId) \(action)", "apply")
        return state.withLock { $0.outcome }
    }

    func learnContacts(accountId: String) throws -> Bool {
        try record("learnContacts \(accountId)", "learnContacts")
        return state.withLock { state in
            let left = max((state.contactSteps[accountId] ?? 1) - 1, 0)
            state.contactSteps[accountId] = left
            return left > 0
        }
    }

    func contactScanPauseSeconds() -> UInt32 { 30 }

    func deleteThread(accountId: String, threadId: String) throws {
        try record("deleteThread \(accountId) \(threadId)", "deleteThread")
    }

    func snooze(accountId: String, threadId: String, untilMs: Int64, onlyIfNoReply: Bool) throws {
        try record("snooze \(threadId) \(onlyIfNoReply)", "snooze")
        state.withLock { state in
            state.snoozed[accountId, default: []].append(SnoozedThread(
                threadId: threadId, accountId: nil, untilMs: untilMs, onlyIfNoReply: onlyIfNoReply,
                subject: "Subject \(threadId)", sender: "Ben", snippet: "Snippet"
            ))
            state.snoozed[accountId]?.sort { $0.untilMs < $1.untilMs }
        }
    }

    func snoozed(accountId: String) throws -> [SnoozedThread] {
        state.withLock { $0.snoozed[accountId] ?? [] }
    }

    // MARK: Notifications

    func unsnooze(accountId: String, threadId: String) throws {
        try record("unsnooze \(threadId)", "unsnooze")
        state.withLock { $0.snoozed[accountId]?.removeAll { $0.threadId == threadId } }
    }

    func wakeDue(accountId: String) throws -> [SnoozedThread] {
        try record("wakeDue \(accountId)", "wakeDue")
        return state.withLock { state in
            let due = state.due.removeValue(forKey: accountId) ?? []
            let ids = Set(due.map(\.threadId)).union(state.answered)
            state.snoozed[accountId]?.removeAll { ids.contains($0.threadId) }
            return due
        }
    }

    func checkForChanges(accountId: String, cursor: String?) throws -> SyncResult {
        try record("check \(accountId) \(cursor ?? "-")", "checkForChanges")
        let delay = state.withLock { $0.checkDelay }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        return state.withLock { state in
            state.changes.removeValue(forKey: accountId)
                ?? SyncResult(cursor: "c-\(accountId)", changedThreads: [], newUnreadInbox: [], named: [], moreNew: 0, notify: state.preferences.notifications, expired: false)
        }
    }

    func badgeCount() throws -> UInt32 { state.withLock { $0.badge } }

    // MARK: Compose

    func signatures(accountId: String) -> [SignatureInfo] {
        state.withLock { $0.signatures[accountId] ?? [] }
    }

    func startAnswer(accountId: String, threadId: String, kind: AnswerKind, dateText: String) throws -> DraftStart {
        try record("startAnswer \(threadId) \(kind)", "startAnswer")
        guard let start = state.withLock({ $0.start }) else { throw NimbraError.NotFound }
        return start
    }

    func saveDraft(accountId: String, draftId: String?, message: OutgoingMessage) throws -> String {
        try record("saveDraft \(accountId) \(draftId ?? "new")", "saveDraft")
        return state.withLock { state in
            state.savedDrafts.append(message)
            return draftId ?? "d\(state.savedDrafts.count)"
        }
    }

    func deleteDraft(accountId: String, draftId: String) throws {
        try record("deleteDraft \(accountId) \(draftId)", "deleteDraft")
    }

    func draftForThread(accountId: String, threadId: String) throws -> DraftMessage {
        try record("draft \(threadId)", "draftForThread")
        guard let draft = state.withLock({ $0.draft }) else { throw NimbraError.NotFound }
        return draft
    }

    func suggestContacts(accountId: String, query: String, present: [String]) throws -> [NimbraCore.Person] {
        try record("suggest \(query)", "suggestContacts")
        return state.withLock { $0.contacts }.filter { !present.contains($0.address) }
    }

    // MARK: Sending

    func queueSend(accountId: String, message: OutgoingMessage, draftId: String?) throws -> OutgoingSend {
        try record("queueSend \(accountId) \(draftId ?? "none")", "queueSend")
        if message.to.isEmpty && message.cc.isEmpty && message.bcc.isEmpty {
            throw NimbraError.Invalid(message: "Add someone to send it to.")
        }
        return state.withLock { state in
            let at = state.now + Int64(state.undoSendSeconds) * 1000
            let send = SampleSend(account: accountId, message: message, deliverAtMs: at) { [weak self] in
                self?.state.withLock { $0.outcomes.isEmpty ? .sent : $0.outcomes.removeFirst() } ?? .sent
            }
            state.sends.append(send)
            return send
        }
    }

    func unsent(accountId: String) throws -> UnsentReport {
        try record("unsent \(accountId)", "unsent")
        return state.withLock { state in
            let report = state.unsent
            state.unsent = UnsentReport(toSend: [], movedToDrafts: [])
            return report
        }
    }

    func waitForConnection(send: OutgoingSend) {
        state.withLock { state in
            state.calls.append("wait \(send.subject())")
            state.waiting[send.accountId(), default: 0] += 1
        }
    }

    func catchUp(accountId: String) throws -> CatchUpResult {
        try record("catchUp \(accountId)", "catchUp")
        return state.withLock { state in
            state.waiting[accountId] = 0
            return state.catchUp
        }
    }

    func pendingWork(accountId: String) throws -> PendingWork {
        state.withLock { state in
            let waiting = state.waiting[accountId] ?? 0
            return PendingWork(
                queuedChanges: 0, waitingMessages: UInt32(waiting),
                nextDeadlineMs: [
                    waiting > 0 ? state.now + 15_000 : state.scheduled.map(\.atMs).min(), state.deadlines[accountId],
                ].compactMap(\.self).min()
            )
        }
    }

    // MARK: Mailboxes · labels, blocking, All inboxes

    /// Every account's labels until a test sets its own.
    static let travel = [NimbraCore.Label(id: "L1", name: "Travel")]

    func cachedAllInboxes() throws -> [NimbraCore.ThreadRow] {
        state.withLock { $0.allInboxes }
    }

    func allInboxes(perAccount: UInt32) throws -> AllInboxesPage {
        try record("allInboxes \(perAccount)", "allInboxes")
        return state.withLock { state in
            let unread = Dictionary(grouping: state.allInboxes.filter(\.unread), by: { $0.accountId ?? "" })
            return AllInboxesPage(
                threads: state.allInboxes,
                unread: unread.map { LabelCount(labelId: $0.key, unread: UInt32($0.value.count), total: 0) },
                failedAccounts: 0
            )
        }
    }

    func cachedEveryMailbox(mailbox: Mailbox) throws -> [NimbraCore.ThreadRow] {
        state.withLock { mailbox == .inbox ? $0.allInboxes : $0.every[mailbox] ?? [] }
    }

    func everyMailbox(mailbox: Mailbox, perAccount: UInt32) throws -> AllInboxesPage {
        try record("everyMailbox \(mailbox) \(perAccount)", "everyMailbox")
        let rows = try cachedEveryMailbox(mailbox: mailbox)
        let unread = Dictionary(grouping: rows.filter(\.unread), by: { $0.accountId ?? "" })
        return AllInboxesPage(
            threads: rows,
            unread: unread.map { LabelCount(labelId: $0.key, unread: UInt32($0.value.count), total: 0) },
            failedAccounts: 0
        )
    }

    func brandLogo(domain: String) throws -> Data? {
        try record("brandLogo \(domain)", "brandLogo")
        return state.withLock { $0.logos[domain] }
    }

    // MARK: Sender pictures

    func avatarSources() -> [AvatarSource] { state.withLock { $0.avatarSources } }

    func setAvatarSources(sources: [AvatarSource]) throws {
        try record("setAvatarSources", "setAvatarSources")
        state.withLock { $0.avatarSources = sources }
    }

    /// As the engine: nothing for mail that failed its checks.
    func senderPicture(address: String, authenticity: Authenticity, pixels: UInt32) throws -> SenderPicture? {
        try record("senderPicture \(address)", "senderPicture")
        let (gate, started) = state.withLock { state in
            state.pictureRequests.append(SenderPictureRequest(address: address, authenticity: authenticity, pixels: pixels))
            state.picturesAsking += 1
            state.mostPicturesAsking = max(state.mostPicturesAsking, state.picturesAsking)
            return (state.pictureGate, state.pictureStarted)
        }
        started?.yield(address)
        gate?.wait()
        return state.withLock { state in
            state.picturesAsking -= 1
            return authenticity == .fail ? nil : state.pictures[address]
        }
    }

    func cachedSenderPictures(requests: [SenderPictureRequest]) -> [SenderPicture?] {
        state.withLock { state in
            state.calls.append("cachedSenderPictures \(requests.count)")
            return requests.map { $0.authenticity == .fail ? nil : state.keptPictures[$0.address] }
        }
    }

    func clearAvatarCache() throws {
        try record("clearAvatarCache", "clearAvatarCache")
        state.withLock { $0.keptPictures = [:] }
    }

    // MARK: Apple contacts

    func setSystemContacts(contacts: [SystemContact]) throws -> UInt32 {
        try record("setSystemContacts \(contacts.count)", "setSystemContacts")
        state.withLock { $0.systemContacts = contacts }
        return UInt32(contacts.count)
    }

    func clearSystemContacts() throws {
        try record("clearSystemContacts", "clearSystemContacts")
        state.withLock { $0.systemContacts = [] }
    }

    func systemContactsCount() throws -> UInt32 {
        UInt32(state.withLock { $0.systemContacts.count })
    }

    // MARK: Account contacts

    func contactsStatus(accountId: String) throws -> ContactsStatus {
        try state.withLock { state in
            try Self.contacts(of: accountId, in: &state)
        }
    }

    func setContactsEnabled(accountId: String, enabled: Bool) throws -> ContactsStatus {
        try record("setContactsEnabled \(accountId) \(enabled)", "setContactsEnabled")
        return try changeContacts(accountId) { status, _ in
            status.enabled = enabled
            status.state = enabled ? .waiting : .off
            if !enabled {
                status.contacts = 0
                status.lastSyncedMs = nil
            }
        }
    }

    /// An app password is checked by the sync, as the engine checks it.
    func syncContacts(accountId: String, force: Bool) throws -> ContactsStatus {
        try record("syncContacts \(accountId) \(force)", "syncContacts")
        return try changeContacts(accountId) { status, state in
            let next: ContactsState = if status.state == .needsAppPassword {
                state.carddavPasswords[accountId] != nil && state.carddavPasswords[accountId] == state.acceptedPassword ? .synced : .needsAppPassword
            } else {
                state.syncStates[accountId] ?? .synced
            }
            status.state = next
            if next == .synced {
                status.contacts = state.syncedCount
                status.lastSyncedMs = state.now
            }
        }
    }

    func cancelContactsSync(accountId: String) {
        state.withLock { $0.calls.append("cancelContactsSync \(accountId)") }
    }

    func beginContactsPermission(accountId: String, redirectUri: String) throws -> SignInRequest {
        try record("beginContacts \(accountId) \(redirectUri)", "beginContactsPermission")
        state.withLock { $0.permissionAccount = accountId }
        return SignInRequest(id: "request-3", url: "https://accounts.google.com/o/oauth2/v2/auth?state=c")
    }

    func finishContactsPermission(requestId: String, callbackUrl: String) throws -> ContactsStatus {
        try record("finishContacts \(requestId)", "finishContactsPermission")
        guard let account = state.withLock({ $0.permissionAccount }) else { throw NimbraError.Invalid(message: "No such sign-in.") }
        return try changeContacts(account) { status, state in
            status.enabled = true
            status.state = state.permissionState
        }
    }

    func setCarddavPassword(accountId: String, password: String?) throws -> ContactsStatus {
        try record("setCarddavPassword \(accountId)", "setCarddavPassword")
        return try changeContacts(accountId) { _, state in
            state.carddavPasswords[accountId] = password
        }
    }

    func searchPeople(query: String, limit: UInt32) -> [FoundPerson] {
        state.withLock { state in
            state.calls.append("searchPeople \(query) \(limit)")
            return Array(state.people.prefix(Int(limit)))
        }
    }

    /// The engine's own answer: it is memory only.
    func peopleSearchQuery(address: String) -> String? {
        NimbraCore.peopleSearchQuery(address: address)
    }

    private func changeContacts(_ accountId: String, _ change: (inout ContactsStatus, inout State) -> Void) throws -> ContactsStatus {
        try state.withLock { state in
            var status = try Self.contacts(of: accountId, in: &state)
            change(&status, &state)
            state.contactsStatuses[accountId] = status
            return status
        }
    }

    private static func contacts(of accountId: String, in state: inout State) throws -> ContactsStatus {
        if let status = state.contactsStatuses[accountId] { return status }
        guard let account = state.accounts.first(where: { $0.id == accountId }) else {
            throw NimbraError.Invalid(message: "There is no such account.")
        }
        let provider: ContactsProvider = switch account.kind {
        case .gmail: .google
        case .microsoft: .microsoft
        case .imap: .cardDav
        }
        return ContactsStatus(accountId: accountId, enabled: true, provider: provider, state: .waiting, contacts: 0, lastSyncedMs: nil)
    }

    func scheduleSend(accountId: String, message: OutgoingMessage, draftId: String?, atMs: Int64) throws -> ScheduledSend {
        try record("schedule \(atMs)", "scheduleSend")
        let item = ScheduledSend(draftId: draftId ?? "d-later", atMs: atMs, subject: message.subject)
        state.withLock { $0.scheduled.append(item) }
        return item
    }

    func scheduledSends(accountId: String) throws -> [ScheduledSend] {
        state.withLock { $0.scheduled }
    }

    func cancelScheduled(accountId: String, draftId: String) throws {
        try record("cancelScheduled \(draftId)", "cancelScheduled")
        state.withLock { $0.scheduled.removeAll { $0.draftId == draftId } }
    }

    func sendDue(accountId: String) throws -> [String] {
        try record("sendDue \(accountId)", "sendDue")
        return []
    }

    // MARK: Reading (files, images, Preferences)

    func downloadAttachment(accountId: String, messageId: String, attachmentId: String) throws -> Data {
        try record("download \(messageId) \(attachmentId)", "downloadAttachment")
        return state.withLock { $0.files[attachmentId] } ?? Data()
    }

    func fetchRemoteImage(url: String) throws -> Data {
        try record("image \(url)", "fetchRemoteImage")
        return Data([0x89, 0x50, 0x4E, 0x47])
    }

    func markReadAfterMs() -> UInt32? { state.withLock { $0.markReadAfterMs } }

    func preferences() -> Preferences { state.withLock { $0.preferences } }

    // MARK: Settings

    func setPreferences(preferences: Preferences) throws {
        try record("setPreferences", "setPreferences")
        state.withLock { $0.preferences = preferences }
    }

    func clearKeptMail() {
        try? record("clearKeptMail", "clearKeptMail")
        state.withLock { state in
            state.cleared = true
            state.cached = [:]
            state.kept = [:]
            state.snoozed = [:]
            state.blocked = [:]
            state.keptPhotos = [:]
            state.allInboxes = []
            state.every = [:]
        }
    }

    func addSignature(accountId: String) throws -> String {
        try record("addSignature \(accountId)", "addSignature")
        return state.withLock { state in
            let id = "s\(state.signatures.values.joined().count + 1)"
            let first = state.signatures[accountId, default: []].isEmpty
            state.signatures[accountId, default: []].append(SignatureInfo(id: id, accountId: accountId, name: "Signature", html: "", isDefault: first))
            return id
        }
    }

    func updateSignature(signatureId: String, name: String, html: String) throws {
        try record("updateSignature \(signatureId)", "updateSignature")
        state.withLock { state in
            for account in state.signatures.keys {
                guard let index = state.signatures[account]?.firstIndex(where: { $0.id == signatureId }) else { continue }
                state.signatures[account]?[index].name = name
                state.signatures[account]?[index].html = html
            }
        }
    }

    func deleteSignature(signatureId: String) throws {
        try record("deleteSignature \(signatureId)", "deleteSignature")
        state.withLock { state in
            for account in state.signatures.keys { state.signatures[account]?.removeAll { $0.id == signatureId } }
        }
    }

    func setDefaultSignature(accountId: String, signatureId: String?) throws {
        try record("setDefaultSignature \(accountId) \(signatureId ?? "none")", "setDefaultSignature")
        state.withLock { state in
            guard var list = state.signatures[accountId] else { return }
            for index in list.indices { list[index].isDefault = list[index].id == signatureId }
            state.signatures[accountId] = list
        }
    }

    func labels(accountId: String) throws -> [NimbraCore.Label] {
        try record("labels \(accountId)", "labels")
        return state.withLock { $0.labels[accountId, default: Self.travel] }
    }

    func createLabel(accountId: String, name: String) throws -> NimbraCore.Label {
        try record("createLabel \(name)", "createLabel")
        let label = NimbraCore.Label(id: "new-\(name)", name: name)
        state.withLock { $0.labels[accountId, default: Self.travel].append(label) }
        return label
    }

    func renameLabel(accountId: String, labelId: String, name: String) throws {
        try record("renameLabel \(labelId) \(name)", "renameLabel")
        state.withLock { state in
            state.labels[accountId] = state.labels[accountId, default: Self.travel].map { $0.id == labelId ? NimbraCore.Label(id: labelId, name: name) : $0 }
        }
    }

    func deleteLabel(accountId: String, labelId: String) throws {
        try record("deleteLabel \(labelId)", "deleteLabel")
        state.withLock { $0.labels[accountId, default: Self.travel].removeAll { $0.id == labelId } }
    }

    func relabel(accountId: String, threadId: String, add: [String], remove: [String]) throws {
        try record("relabel \(threadId) +\(add) -\(remove)", "relabel")
    }

    func moveToLabel(accountId: String, threadId: String, labelId: String, from: Mailbox) throws {
        try record("moveToLabel \(threadId) \(labelId) \(from)", "moveToLabel")
    }

    func blockSender(accountId: String, address: String, threadId: String?, from: Mailbox) throws {
        try record("block \(address) \(threadId ?? "-") \(from)", "blockSender")
        state.withLock { $0.blocked[accountId, default: []].append(address) }
    }

    func unblockSender(accountId: String, address: String, threadId: String?) throws {
        try record("unblock \(address) \(threadId ?? "-")", "unblockSender")
        state.withLock { $0.blocked[accountId]?.removeAll { $0 == address } }
    }

    func moveToInbox(accountId: String, threadId: String, from: Mailbox) throws -> ActionOutcome {
        try record("moveToInbox \(threadId) \(from)", "moveToInbox")
        return .done
    }

    func blockedSenders(accountId: String) throws -> [String] {
        state.withLock { $0.blocked[accountId] ?? [] }
    }
}

/// Rows and accounts for the tests.
nonisolated enum Fixture {
    static let gmail = NimbraCore.Account(id: "g1", email: "ana@gmail.com", kind: .gmail, isDefault: true)
    static let imap = NimbraCore.Account(id: "i1", email: "ana@example.org", kind: .imap, isDefault: false)

    /// `from`: the row's `senderAddress` (nil, as rows kept by core 0.1.0).
    static func row(
        _ id: String, unread: Bool = false, at seconds: Int64 = 1_800_000_000, labels: [String] = ["INBOX"], from: String? = nil,
        authenticity: Authenticity = .unknown
    ) -> NimbraCore.ThreadRow {
        NimbraCore.ThreadRow(
            id: id, accountId: nil, sender: "Ben", senderAddress: from, subject: "Subject \(id)", snippet: "Snippet", timestampMs: seconds * 1000,
            messageCount: 1, unread: unread, starred: false, labels: labels, participants: "", loaded: false,
            brandDomain: nil, authenticity: authenticity
        )
    }

    static let preferences = Preferences(
        notifications: true, originalView: true, loadImages: false, darkEmails: true, markRead: .open,
        checkEverySeconds: 60, undoSendSeconds: 10, quoteReplies: true, badge: true, notificationSound: true,
        newestFirst: false, subjectOwnLine: true, textSize: .default
    )

    static func snoozed(_ id: String, at ms: Int64, reminder: Bool = false) -> SnoozedThread {
        SnoozedThread(threadId: id, accountId: nil, untilMs: ms, onlyIfNoReply: reminder, subject: "Subject \(id)", sender: "Ben", snippet: "Snippet")
    }

    static let oauth = OAuthConfig(
        googleClientID: "1234-abc.apps.googleusercontent.com",
        microsoftClientID: "6731de76-14a6-49ae-97bc-6eba6914391e",
        bundleID: "com.riangle.nimbra"
    )

    @MainActor
    static func app(_ engine: FakeEngine, oauth: OAuthConfig = oauth, contacts: any ContactSource = FakeContactSource()) -> AppModel {
        // Never the iPhone's contacts.
        let app = AppModel(host: EngineHost(engine: engine, oauth: oauth), contacts: contacts)
        // MARK: Notifications
        // Never the real notification center, background scheduler or defaults.
        app.notifier = FakeNotifier()
        app.refreshScheduler = FakeRefreshScheduler()
        app.notificationStore = NotificationStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        app.placeStore = PlaceStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        return app
    }
}
