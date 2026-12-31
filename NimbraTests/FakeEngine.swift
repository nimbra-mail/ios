import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// An engine the tests set up: accounts, rows by mailbox, counts, and failures to throw.
/// It records every call that changes something.
nonisolated final class FakeEngine: MailEngine {
    struct State {
        var accounts: [NimbraCore.Account] = []
        /// What Gmail lists as "Send mail as", by account (`refreshAliases`).
        var gmailAliases: [String: [NimbraCore.Alias]] = [:]
        /// What each alias's signature follows, by account then lowercased address.
        var aliasSignatures: [String: [String: AliasSignatureChoice]] = [:]
        var cached: [ListingKey: [NimbraCore.ThreadRow]] = [:]
        /// Threads as the account has them now, by account then id (`threadSummaries`);
        /// one not there is gone.
        var remote: [String: [String: NimbraCore.ThreadRow]] = [:]
        /// What `refreshMailbox` brings (then kept as cached).
        var fresh: [ListingKey: ThreadPage] = [:]
        /// Holds each `refreshMailbox` until signalled, once it said it started (a slow
        /// first download).
        var refreshGate: DispatchSemaphore?
        /// Holds `senderThreads` until signalled.
        var senderGate: DispatchSemaphore?
        /// Holds `apply` until signalled.
        var applyGate: DispatchSemaphore?
        /// Holds `deleteThread` until signalled.
        var deleteGate: DispatchSemaphore?
        /// Holds a count response after it was read, so the listing can overlap a newer request.
        var countsGate: DispatchSemaphore?
        var refreshStarted: AsyncStream<String>.Continuation?
        /// Holds each `allInboxes` and `everyMailbox` until signalled, once it said it
        /// started (a Space switched while every account's mailbox is on its way).
        var everyGate: DispatchSemaphore?
        var everyStarted: AsyncStream<Mailbox>.Continuation?
        var more: [ListingKey: ThreadPage] = [:]
        /// What `loadMore` answers for one page token, over `more`.
        var morePages: [String: ThreadPage] = [:]
        var counts: [String: [LabelCount]] = [:]
        var discovery: Discovery = .unknown
        /// What `discoverJmap` finds: nil, no JMAP server.
        var jmap: JmapDiscovery?
        /// The last API token handed to `addJmapAccount` or `updateJmapToken`, or password to
        /// `addJmapPasswordAccount`.
        var token: String?
        /// A failure for the next call of a method, by its name ("apply", "refreshMailbox").
        /// Errors to throw by method, each for as many calls as it says.
        var failures: [String: (error: NimbraError, times: Int)] = [:]
        var calls: [String] = []
        /// Thread ids with files attached, for `attachmentFlags` (others: none).
        var withFiles: Set<String> = []
        /// The runs `attachmentFlags` was asked, apart from `calls` (it runs in the background).
        var filesAsked: [[String]] = []
        /// The label ids `counts` was last asked about.
        var countsAsked: [String] = []
        var added: NimbraCore.Account?
        /// The password `addImapAccount` or `updateImapPassword` was last given.
        var password: String?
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
        var savedThread: String?
        // MARK: Sending
        /// What `deliver` says, in turn; `.sent` once they run out.
        var outcomes: [SendOutcome] = []
        var sends: [SampleSend] = []
        var unsent = UnsentReport(toSend: [], movedToDrafts: [])
        var waiting: [String: Int] = [:]
        var catchUp = CatchUpResult(changes: 0, sent: 0, movedToDrafts: [], done: true)
        var scheduled: [ScheduledSend] = []
        /// The draft `scheduleSend` saves, when not the one it is given: an IMAP account's
        /// server makes another at every save.
        var savedAgainAs: String?
        /// `saveDraft` makes another draft too, and the schedule goes along to it.
        var savesMoveSchedule = false
        /// What became of the copy in Sent of each message `queueSend` makes, once sent.
        var sentCopy: SentCopy?
        /// What the next `sendDueWithReport` answers (then off `scheduled`), as the engine
        /// says what left the list.
        var dueReports: [ScheduledReport] = []
        /// What `fileSentCopies` answers, by account (nil: nothing was kept).
        var filedCopies: [String: SentCopy] = [:]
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
        /// What `applyMany` and `relabelMany` answer for a thread, by id (else as `outcome`).
        var manyOutcomes: [String: ThreadOutcome] = [:]
        /// Holds each `applyMany` and `relabelMany` until signalled, once it said it started.
        var manyGate: DispatchSemaphore?
        var manyStarted: AsyncStream<[String]>.Continuation?
        /// Holds each `saveDraft` and `scheduleSend` until signalled, once it said it started.
        var saveGate: DispatchSemaphore?
        var saveStarted: AsyncStream<String>.Continuation?
        var files: [String: Data] = [:]
        // MARK: Notifications
        var preferences = Fixture.preferences
        /// What `senderThreads` answers, by "account page" ("first" for the first).
        var senderPages: [String: ThreadPage] = [:]
        /// Snoozes by account, soonest first.
        var snoozed: [String: [SnoozedThread]] = [:]
        /// What `wakeDue` brings back, by account (then out of `snoozed`).
        var due: [String: [SnoozedThread]] = [:]
        /// Reminders `wakeDue` drops without bringing them back: somebody replied.
        var answered: Set<String> = []
        /// What `checkForChanges` answers, by account; the cursor it is given is recorded.
        var changes: [String: SyncResult] = [:]
        var badge: UInt32 = 0
        /// What `countUnreadElsewhere` answers, by account; `badgeCount` adds what it last
        /// answered while Preferences count all folders.
        var elsewhere: [String: UInt32] = [:]
        var countedElsewhere: [String: UInt32] = [:]
        /// How many messages each account's Trash and Spam hold, for `emptyBin`.
        var binned: [String: [MessageBin: UInt32]] = [:]
        /// What `draftState` answers, by draft id (else `saved`).
        var draftStates: [String: DraftState] = [:]
        var deadlines: [String: Int64] = [:]
        /// How long `checkForChanges` takes (a slow server).
        var checkDelay: TimeInterval = 0
        var checkDelayByAccount: [String: TimeInterval] = [:]
        // MARK: Mailboxes
        /// Each account's labels (the Mailboxes' labels section), by id and name.
        var labels: [String: [NimbraCore.Label]] = [:]
        var blocked: [String: [String]] = [:]
        // MARK: Calendars (`FakeEngine+Calendar`)
        var calendar = FakeCalendar()
        // MARK: Filters (`FakeEngine+Filters`)
        var filters: [String: [MailFilter]] = [:]
        /// What `filterProblem` answers.
        var filterProblem: FilterProblem?
        /// How much mail each search catches (others: none), what `applyFilter` changes, and
        /// what each account's sweep does.
        var matching: [String: UInt32] = [:]
        var applied: UInt32 = 0
        var swept: [String: UInt32] = [:]
        var allInboxes: [NimbraCore.ThreadRow] = []
        var allInboxesPageRows: [NimbraCore.ThreadRow]?
        /// Every account's other mailboxes (Starred, Sent…), by mailbox.
        var every: [Mailbox: [NimbraCore.ThreadRow]] = [:]
        /// Each account's kept profile photo, and what `accountPhoto` answers.
        var keptPhotos: [String: Data] = [:]
        var photos: [String: AccountPhoto] = [:]
        /// The pictures the user chose, which come before the provider's.
        var chosenPictures: [String: Data] = [:]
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
        /// The colours picked behind initials, by lowercased address, and every address asked.
        var avatarColors: [String: String] = [:]
        var avatarColorsAsked: [String] = []
        // MARK: Links
        /// What `findLinkedMessage` finds, by Message-ID.
        var linked: [String: LinkedMessage] = [:]
        // MARK: Pictures in signatures
        /// The pictures kept for signatures, by their `nimbra-sig:` address.
        var signaturePictures: [String: Data] = [:]
        // MARK: Apple Contacts
        /// The cards last handed over.
        var systemContacts: [SystemContact] = []
        // MARK: People
        var people: [FoundPerson] = []
        // MARK: Push
        /// What `enablePush` and `renewPush` answer, by account (else a week from `now`).
        var pushAnswers: [String: PushRegistration] = [:]
        /// Every target `enablePush` and `renewPush` were given, and every device registered.
        var pushTargets: [PushTarget] = []
        var pushDevices: [(server: PushServer, token: String, environment: PushEnvironment)] = []
        /// The `existing` registration each `enablePush` was given.
        var pushReplaced: [PushRegistration?] = []
        // MARK: Storage and backup
        /// What each account takes, by id (`storage`); none counts 0.
        var storage: [String: UInt64] = [:]
        /// What `exportSettings` makes.
        var backup = Data(#"{"nimbra":"settings"}"#.utf8)
        /// What `reviewSettingsBackup` and `importSettingsBackup` say; nil: not a backup.
        var backupReview: BackupReview?
        /// The bytes last reviewed or imported.
        var backupRead: Data?
        // MARK: Account settings
        /// What `roleFolders` answers, by account.
        var roleFolders: [String: [RoleFolder]] = [:]
        // MARK: Templates (`FakeEngine+Templates`)
        var templateBook = TemplateBook()
        /// The templates in the backup, added by `importSettingsBackup`.
        var backupTemplates: [MailTemplate] = []
        /// Holds each `templates` until signalled, once it said it started.
        var templatesGate: DispatchSemaphore?
        var templatesStarted: AsyncStream<Void>.Continuation?
        // MARK: Spaces
        /// The Spaces, as the engine keeps them (`FakeEngine+Spaces`).
        var spaceBook = SpaceBook()
        // MARK: Signing and encrypting (`FakeEngine+Security`)
        /// What each account signs and encrypts with, by id (none: nothing).
        var securities: [String: AccountSecurity] = [:]
        /// What `protectionProblem` answers.
        var problem: @Sendable (OutgoingMessage) -> ProtectionProblem? = { _ in nil }
        /// Each account's own key and certificate.
        var ownKeys: [String: OpenPgpKey] = [:]
        var certificates: [String: SecurityCertificate] = [:]
        /// People's keys, the ones their domains and the key server have, and the addresses
        /// `missingOpenpgpKeys` answers with.
        var book: [KnownOpenPgpKey] = []
        var onDomain: Set<String> = []
        var onServer: Set<String> = []
        var keyless: Set<String> = []
        /// Every message `queueSend` and `scheduleSend` took, and whose it is.
        var queued: [(account: String, message: OutgoingMessage)] = []
        // MARK: Inbox categories and messages (`FakeEngine+Messages`)
        /// How each inbox is divided (else whole, as the engine has it until one is chosen),
        /// and what was chosen for a sender, by lowercased address.
        var categories: [String: InboxCategories] = [:]
        var senderCategories: [String: InboxCategory] = [:]
        /// The first page of each list of messages, and the ones after it by name.
        var messagePages: [ListingKey: ThreadPage] = [:]
        var nextMessages: [String: ThreadPage] = [:]
        var foundMessages = ThreadPage(threads: [], nextPage: nil)
        /// What `search` finds, by account, then page ("": the first); the accounts it cannot
        /// reach; and each account and page it was asked.
        var found: [String: [String: ThreadPage]] = [:]
        var unsearchable: Set<String> = []
        var searched: [String] = []
        /// The accounts an every-account list could not reach.
        var unreached: Set<String> = []
        // MARK: Gatekeeper (`FakeEngine+Gatekeeper`)
        /// The accounts that hold mail back, and what waits in each.
        var screening: Set<String> = []
        var held: [String: [NimbraCore.ThreadRow]] = [:]
        /// What `checkScreener` finds: then what waits.
        var heldFresh: [String: [NimbraCore.ThreadRow]]?
        /// What an answer took off `held`, for Undo, by "account address".
        var answeredHeld: [String: [NimbraCore.ThreadRow]] = [:]
        /// Holds each `screenerWaiting` after it was read, once it said it started.
        var heldGate: DispatchSemaphore?
        var heldStarted: AsyncStream<Void>.Continuation?
        /// Who the engine reads a due draft's sender as, once: what `draft` answers by id.
        var drafts: [String: DraftMessage] = [:]
    }

    let state = Mutex(State())

    init(accounts: [NimbraCore.Account] = []) {
        state.withLock { $0.accounts = accounts }
    }

    var calls: [String] { state.withLock { $0.calls } }

    /// The next call to `method` throws `error` (the next `times` calls).
    func fail(_ method: String, with error: NimbraError, times: Int = 1) {
        state.withLock { $0.failures[method] = (error, times) }
    }

    func record(_ call: String, _ method: String) throws {
        try state.withLock { state in
            state.calls.append(call)
            guard let (error, times) = state.failures[method] else { return }
            state.failures[method] = times > 1 ? (error, times - 1) : nil
            throw error
        }
    }

    /// As `record`, for a read the tests do not count.
    func failing(_ method: String) throws {
        try state.withLock { state in
            guard let (error, times) = state.failures[method] else { return }
            state.failures[method] = times > 1 ? (error, times - 1) : nil
            throw error
        }
    }

    // MARK: Setup

    func flush() -> Bool { true }
    func checkIntervalSeconds() -> UInt32 { 60 }
    func changeWatch(accountId: String) throws -> any ChangeWatchProtocol {
        throw NimbraError.Offline
    }

    // MARK: Accounts

    func accounts() -> [NimbraCore.Account] {
        state.withLock { state in state.accounts.map { state.spaceBook.placing($0) } }
    }

    func setDefaultAccount(accountId: String) throws {
        try record("setDefault \(accountId)", "setDefaultAccount")
        state.withLock { state in
            for index in state.accounts.indices { state.accounts[index].isDefault = state.accounts[index].id == accountId }
        }
    }

    func setAccountNickname(accountId: String, nickname: String) throws {
        try record("nickname \(accountId) \(nickname)", "setAccountNickname")
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
            state.accounts[index].nickname = nickname.trimmingCharacters(in: .whitespaces)
        }
    }

    func setAccountColor(accountId: String, color: String?) throws {
        try record("color \(accountId) \(color ?? "none")", "setAccountColor")
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
            state.accounts[index].color = color?.lowercased()
        }
    }

    // MARK: Storage and backup

    func storage() -> [AccountStorage] {
        state.withLock { state in state.accounts.map { AccountStorage(accountId: $0.id, bytes: state.storage[$0.id] ?? 0) } }
    }

    func clearAccountMail(accountId: String) throws {
        try record("clearAccountMail \(accountId)", "clearAccountMail")
        state.withLock { state in
            state.storage[accountId] = 0
            state.cached = state.cached.filter { $0.key.account != accountId }
        }
    }

    func exportSettings() throws -> Data {
        try record("exportSettings", "exportSettings")
        return state.withLock { $0.backup }
    }

    func reviewSettingsBackup(bytes: Data) throws -> BackupReview {
        try record("reviewSettingsBackup", "reviewSettingsBackup")
        return try state.withLock { state in
            state.backupRead = bytes
            guard let review = state.backupReview else { throw NimbraError.Invalid(message: "This file is not a Nimbra settings backup.") }
            return review
        }
    }

    /// Adds the review's `added` accounts, as Gmail accounts, signed out.
    func importSettingsBackup(bytes: Data) throws -> BackupReview {
        try record("importSettingsBackup", "importSettingsBackup")
        return try state.withLock { state in
            state.backupRead = bytes
            guard let review = state.backupReview else { throw NimbraError.Invalid(message: "This file is not a Nimbra settings backup.") }
            for email in review.added {
                state.accounts.append(NimbraCore.Account(
                    id: "added-\(email)", email: email, kind: .gmail, isDefault: false, aliases: [], fastmail: false,
                    jmapPassword: false, replyTo: "", gmailSignature: false
                ))
            }
            state.templateBook.templates += state.backupTemplates
            return review
        }
    }

    func removeAccount(accountId: String) throws {
        try record("remove \(accountId)", "removeAccount")
        state.withLock { $0.accounts.removeAll { $0.id == accountId } }
    }

    func addAlias(accountId: String, address: String, name: String) throws {
        try record("addAlias \(accountId) \(address) \(name)", "addAlias")
        try state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else {
                throw NimbraError.Invalid(message: "There is no such account.")
            }
            guard address.contains("@") else { throw NimbraError.Invalid(message: "That is not an email address.") }
            state.accounts[index].aliases.append(NimbraCore.Alias(address: address, name: name, fromGmail: false))
        }
    }

    func removeAlias(accountId: String, address: String) throws {
        try record("removeAlias \(accountId) \(address)", "removeAlias")
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
            state.accounts[index].aliases.removeAll { $0.address == address }
        }
    }

    func refreshAliases(accountId: String) throws -> [NimbraCore.Alias] {
        try record("refreshAliases \(accountId)", "refreshAliases")
        return state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return [] }
            if let listed = state.gmailAliases[accountId] {
                state.accounts[index].aliases = listed + state.accounts[index].aliases.filter { !$0.fromGmail }
            }
            return state.accounts[index].aliases
        }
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
        state.withLock { $0.chosenPictures[accountId] ?? $0.keptPhotos[accountId] }
    }

    /// As the engine: at most 1 MB, else `Invalid`.
    func setAccountPicture(accountId: String, bytes: Data) throws -> ImageKind {
        try record("setAccountPicture \(accountId) \(bytes.count)", "setAccountPicture")
        guard bytes.count <= 1_000_000 else { throw NimbraError.Invalid(message: "That picture is too large. Choose one under 1 MB.") }
        state.withLock { $0.chosenPictures[accountId] = bytes }
        return .jpeg
    }

    func clearAccountPicture(accountId: String) throws {
        try record("clearAccountPicture \(accountId)", "clearAccountPicture")
        state.withLock { $0.chosenPictures[accountId] = nil }
    }

    func chosenAccountPicture(accountId: String) throws -> Data? {
        state.withLock { $0.chosenPictures[accountId] }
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
        state.withLock { $0.password = password }
        return keepAdded(kind: .imap, email: email)
    }

    func updateImapPassword(accountId: String, password: String) throws -> NimbraCore.Account {
        try record("updateImapPassword \(accountId)", "updateImapPassword")
        state.withLock { $0.password = password }
        guard let account = state.withLock({ $0.accounts.first { $0.id == accountId } }) else { throw NimbraError.NotFound }
        return account
    }

    func discoverJmap(email: String) throws -> JmapDiscovery? {
        try record("discoverJmap \(email)", "discoverJmap")
        return state.withLock { $0.jmap }
    }

    func addJmapAccount(email: String, sessionUrl: String, token: String) throws -> NimbraCore.Account {
        try record("addJmap \(email) \(sessionUrl)", "addJmapAccount")
        state.withLock { $0.token = token }
        // As the engine does: Fastmail's when its session is on Fastmail's own server.
        return keepAdded(kind: .jmap, email: email, fastmail: URL(string: sessionUrl)?.host() == "api.fastmail.com")
    }

    func addJmapPasswordAccount(email: String, sessionUrl: String, password: String, login: String?) throws -> NimbraCore.Account {
        try record("addJmapPassword \(email) \(sessionUrl)", "addJmapPasswordAccount")
        state.withLock { $0.token = password }
        return keepAdded(kind: .jmap, email: email)
    }

    func updateJmapToken(accountId: String, token: String) throws -> NimbraCore.Account {
        try record("updateJmapToken \(accountId)", "updateJmapToken")
        state.withLock { $0.token = token }
        guard let account = state.withLock({ $0.accounts.first { $0.id == accountId } }) else { throw NimbraError.NotFound }
        return account
    }

    private func keepAdded(kind: AccountKind, email: String = "new@example.com", fastmail: Bool = false) -> NimbraCore.Account {
        let account = NimbraCore.Account(id: "added", email: email, kind: kind, isDefault: false, aliases: [], fastmail: fastmail)
        state.withLock { state in
            // As the engine: with Spaces, a new account joins the Space shown.
            state.spaceBook.pin(state.accounts.map(\.id))
            state.accounts.append(account)
            state.spaceBook.joined(account.id)
        }
        return account
    }

    // MARK: Mailboxes

    func mailboxes(accountId: String) throws -> [MailboxEntry] {
        let account = state.withLock { $0.accounts.first { $0.id == accountId } }
        guard let account else { throw NimbraError.Invalid(message: "no such account") }
        guard !account.off else { throw Self.turnedOff }
        let style = try inboxCategories(accountId: accountId).style
        let categories: [Nimbra.SplitCategory] = switch style {
        case .off: []
        case .categories: Nimbra.SplitCategory.categories
        case .importantOther: [.important, .other]
        }
        let split = categories.isEmpty ? [] : [MailboxEntry(mailbox: .inbox, section: .split, name: nil)]
            + categories.map { MailboxEntry(mailbox: $0.mailbox, section: .split, name: nil) }
        // As the engine: a shared mailbox's folders are only in `labels`.
        let labels = state.withLock { $0.labels[accountId, default: Self.travel] }.filter { $0.shared == nil }
        return split + [MailboxEntry(mailbox: .starred, section: .mailboxes, name: nil)]
            + labels.map { MailboxEntry(mailbox: .label(id: $0.id), section: .labels, name: $0.name, color: $0.color) }
    }

    func threadSummaries(accountId: String, threadIds: [String]) throws -> [NimbraCore.ThreadRow?] {
        try record("summaries \(accountId) \(threadIds.joined(separator: ","))", "threadSummaries")
        return state.withLock { state in threadIds.map { state.remote[accountId]?[$0] } }
    }

    func threadSummary(accountId: String, threadId: String) throws -> NimbraCore.ThreadRow {
        try record("summary \(accountId) \(threadId)", "threadSummary")
        guard let row = state.withLock({ $0.remote[accountId]?[threadId] }) else { throw NimbraError.NotFound }
        return row
    }

    func cachedThreads(accountId: String, mailbox: Mailbox) throws -> [NimbraCore.ThreadRow] {
        state.withLock { $0.cached[ListingKey(account: accountId, mailbox: mailbox)] ?? [] }
    }

    func refreshMailbox(accountId: String, mailbox: Mailbox) throws -> ThreadPage {
        let key = ListingKey(account: accountId, mailbox: mailbox)
        let (gate, started) = state.withLock { ($0.refreshGate, $0.refreshStarted) }
        started?.yield(accountId)
        gate?.wait()
        if state.withLock({ $0.accounts.first { $0.id == accountId }?.off ?? false }) { throw Self.turnedOff }
        try record("refresh \(accountId)", "refreshMailbox")
        return state.withLock { state in
            let page = state.fresh[key] ?? ThreadPage(threads: state.cached[key] ?? [], nextPage: nil)
            state.cached[key] = page.threads
            return page
        }
    }

    func loadMore(accountId: String, mailbox: Mailbox, page: String) throws -> ThreadPage {
        try record("loadMore \(page)", "loadMore")
        return state.withLock { $0.morePages[page] ?? $0.more[ListingKey(account: accountId, mailbox: mailbox)] ?? ThreadPage(threads: [], nextPage: nil) }
    }

    func attachmentFlags(accountId: String, mailbox: Mailbox, threadIds: [String], newestMs: Int64) throws -> [Bool?] {
        state.withLock { state in
            state.filesAsked.append(threadIds)
            return threadIds.map { state.withFiles.contains($0) }
        }
    }

    func cachedCounts(accountId: String) throws -> [LabelCount] {
        state.withLock { $0.counts[accountId] ?? [] }
    }

    func counts(accountId: String, labelIds: [String]) throws -> [LabelCount] {
        try record("counts \(accountId)", "counts")
        state.withLock { $0.countsAsked = labelIds }
        let counts = try cachedCounts(accountId: accountId)
        state.withLock { $0.countsGate }?.wait()
        return counts
    }

    func search(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage {
        try record("search \(query)", "search")
        return try state.withLock { state in
            state.searched.append(accountId + (page.map { " \($0)" } ?? ""))
            if state.unsearchable.contains(accountId) { throw NimbraError.Offline }
            return state.found[accountId]?[page ?? ""] ?? ThreadPage(threads: [], nextPage: nil)
        }
    }

    // MARK: Reading

    func cachedThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread? {
        try failing("cachedThread")
        return state.withLock { $0.kept[threadId] }
    }

    func readThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread {
        try record("read \(threadId)", "readThread")
        if let thread = state.withLock({ $0.threads[threadId] }) { return thread }
        let message = MailMessage(
            key: "", from: NimbraCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: "<m1@example.com>",
            timestampMs: 1_800_000_000_000, snippet: "Friday?", blocks: [], text: "Friday at noon?", html: nil,
            attachments: [], unsubscribe: nil, authenticity: .unknown, ownCopy: false
        )
        return NimbraCore.MailThread(id: threadId, messages: [message])
    }

    // MARK: Links

    func findLinkedMessage(messageId: String) throws -> LinkedMessage? {
        try record("findLinked \(messageId)", "findLinkedMessage")
        return state.withLock { $0.linked[messageId] }
    }

    // MARK: Pictures in signatures

    /// Keeps any bytes, as a picture of 300 × 96 pixels.
    func addSignaturePicture(bytes: Data) throws -> KeptSignaturePicture {
        try record("addSignaturePicture \(bytes.count)", "addSignaturePicture")
        return state.withLock { state in
            let id = String(format: "%064x", state.signaturePictures.count + 1)
            state.signaturePictures["nimbra-sig:\(id)"] = bytes
            return KeptSignaturePicture(id: id, src: "nimbra-sig:\(id)", width: 300, height: 96)
        }
    }

    func signaturePictureDataUri(src: String) -> String? {
        let bytes = state.withLock { $0.signaturePictures[src] }
        return bytes.map { "data:image/png;base64,\($0.base64EncodedString())" }
    }

    func signatureHtmlShown(html: String) -> String {
        let sources = state.withLock { Array($0.signaturePictures.keys) }
        return sources.reduce(html) { shown, src in
            shown.replacingOccurrences(of: src, with: signaturePictureDataUri(src: src) ?? "")
        }
    }

    // MARK: Actions

    func apply(accountId: String, threadId: String, action: ThreadAction) throws -> ActionOutcome {
        state.withLock { $0.applyGate }?.wait()
        try record("apply \(threadId) \(action)", "apply")
        return state.withLock { $0.outcome }
    }

    func applyMany(accountId: String, threadIds: [String], action: ThreadAction) throws -> [ThreadOutcome] {
        holdMany(threadIds)
        try record("applyMany \(threadIds.joined(separator: ",")) \(action)", "applyMany")
        return manyOutcomes(threadIds)
    }

    func relabelMany(accountId: String, threadIds: [String], add: [String], remove: [String]) throws -> [ThreadOutcome] {
        holdMany(threadIds)
        try record("relabelMany \(threadIds.joined(separator: ",")) +\(add) -\(remove)", "relabelMany")
        return manyOutcomes(threadIds)
    }

    private func holdMany(_ threadIds: [String]) {
        let (gate, started) = state.withLock { ($0.manyGate, $0.manyStarted) }
        started?.yield(threadIds)
        gate?.wait()
    }

    private func manyOutcomes(_ threadIds: [String]) -> [ThreadOutcome] {
        state.withLock { state in
            threadIds.map { state.manyOutcomes[$0] ?? (state.outcome == .queued ? .queued : .done) }
        }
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
        state.withLock { $0.deleteGate }?.wait()
        try record("deleteThread \(accountId) \(threadId)", "deleteThread")
    }

    func emptyBin(accountId: String, bin: MessageBin) throws -> UInt32 {
        try record("emptyBin \(accountId) \(bin)", "emptyBin")
        return state.withLock { $0.binned[accountId]?.removeValue(forKey: bin) ?? 0 }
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
        let delay = state.withLock { $0.checkDelayByAccount[accountId] ?? $0.checkDelay }
        if delay > 0 { Thread.sleep(forTimeInterval: delay) }
        return state.withLock { state in
            state.changes.removeValue(forKey: accountId)
                ?? SyncResult(cursor: "c-\(accountId)", changedThreads: [], newUnreadInbox: [], named: [], moreNew: 0, notify: state.preferences.notifications, expired: false)
        }
    }

    func badgeCount() throws -> UInt32 {
        state.withLock { state in
            state.badge + (state.preferences.badgeAllFolders ? state.countedElsewhere.values.reduce(0, +) : 0)
        }
    }

    func countUnreadElsewhere(accountId: String) throws -> UInt32 {
        try record("countUnreadElsewhere \(accountId)", "countUnreadElsewhere")
        return state.withLock { state in
            let count = state.elsewhere[accountId] ?? 0
            state.countedElsewhere[accountId] = count
            return count
        }
    }

    // MARK: Compose

    func signatures(accountId: String) -> [SignatureInfo] {
        state.withLock { $0.signatures[accountId] ?? [] }
    }

    func startAnswer(accountId: String, threadId: String, kind: AnswerKind, dateText: String) throws -> DraftStart {
        try record("startAnswer \(threadId) \(kind)", "startAnswer")
        guard let start = state.withLock({ $0.start }) else { throw NimbraError.NotFound }
        return start
    }

    /// Answers in thread `t<n>` for the n-th save, as Gmail moves a draft that is not a
    /// reply to a new thread at every save (`savedThread` overrides it; "" when not known).
    func saveDraft(accountId: String, draftId: String?, message: OutgoingMessage) throws -> SavedDraft {
        let (gate, started) = state.withLock { ($0.saveGate, $0.saveStarted) }
        started?.yield(message.subject)
        gate?.wait()
        try record("saveDraft \(accountId) \(draftId ?? "new")", "saveDraft")
        // As the engine: an account turned off meanwhile takes no draft.
        if state.withLock({ $0.accounts.first { $0.id == accountId }?.off ?? false }) { throw Self.turnedOff }
        return state.withLock { state in
            state.savedDrafts.append(message)
            let another = state.savesMoveSchedule ? state.savedAgainAs : nil
            let id = another ?? draftId ?? "d\(state.savedDrafts.count)"
            if let another {
                state.scheduled = state.scheduled.map {
                    $0.draftId == draftId ? ScheduledSend(draftId: another, atMs: $0.atMs, subject: $0.subject) : $0
                }
            }
            return SavedDraft(id: id, messageId: "m\(state.savedDrafts.count)", threadId: state.savedThread ?? "t\(state.savedDrafts.count)")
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

    func draft(accountId: String, draftId: String) throws -> DraftMessage {
        try record("draftByID \(draftId)", "draft")
        guard let draft = state.withLock({ $0.drafts[draftId] ?? $0.draft }) else { throw NimbraError.NotFound }
        return draft
    }

    func draftState(accountId: String, draftId: String, threadId: String?, savedAtMs: Int64) throws -> DraftState {
        try record("draftState \(draftId) \(threadId ?? "-")", "draftState")
        return state.withLock { $0.draftStates[draftId] ?? .saved }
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
            let send = SampleSend(account: accountId, message: message, deliverAtMs: at, sentCopy: state.sentCopy) { [weak self] in
                self?.state.withLock { $0.outcomes.isEmpty ? .sent : $0.outcomes.removeFirst() } ?? .sent
            }
            state.sends.append(send)
            state.queued.append((accountId, message))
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
        let (gate, started) = state.withLock { ($0.everyGate, $0.everyStarted) }
        started?.yield(.inbox)
        gate?.wait()
        try record("allInboxes \(perAccount)", "allInboxes")
        return state.withLock { state in
            let rows = (state.allInboxesPageRows ?? state.allInboxes).filter { !state.unreached.contains($0.accountId ?? "") }
            let unread = Dictionary(grouping: rows.filter(\.unread), by: { $0.accountId ?? "" })
            return AllInboxesPage(
                threads: rows,
                unread: unread.map { LabelCount(labelId: $0.key, unread: UInt32($0.value.count), total: 0) },
                failedAccounts: UInt32(state.unreached.count)
            )
        }
    }

    func cachedEveryMailbox(mailbox: Mailbox) throws -> [NimbraCore.ThreadRow] {
        state.withLock { mailbox == .inbox ? $0.allInboxes : $0.every[mailbox] ?? [] }
    }

    func everyMailbox(mailbox: Mailbox, perAccount: UInt32) throws -> AllInboxesPage {
        let (gate, started) = state.withLock { ($0.everyGate, $0.everyStarted) }
        started?.yield(mailbox)
        gate?.wait()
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

    func avatarColor(address: String) -> String? {
        state.withLock { state in
            state.avatarColorsAsked.append(address)
            return state.avatarColors[address.lowercased()]
        }
    }

    func setAvatarColor(address: String, color: String?) throws {
        try record("setAvatarColor \(address) \(color ?? "none")", "setAvatarColor")
        state.withLock { $0.avatarColors[address.lowercased()] = color }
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

    /// As the engine: an account's picture for its own address, received mail only on `pass`.
    func ownPicture(address: String, held: MailHeld) -> OwnPicture? {
        state.withLock { state in
            state.calls.append("ownPicture \(address)")
            guard let account = state.accounts.first(where: { $0.email.lowercased() == address.lowercased() }) else { return nil }
            if case .received(let authenticity) = held, authenticity != .pass { return nil }
            guard let bytes = state.chosenPictures[account.id] ?? state.keptPhotos[account.id] else { return nil }
            return OwnPicture(accountId: account.id, bytes: bytes, kind: .png)
        }
    }

    // MARK: Apple Contacts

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

    // MARK: People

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

    func scheduleSend(accountId: String, message: OutgoingMessage, draftId: String?, atMs: Int64) throws -> ScheduledSend {
        let (gate, started) = state.withLock { ($0.saveGate, $0.saveStarted) }
        started?.yield(message.subject)
        gate?.wait()
        try record("schedule \(atMs)", "scheduleSend")
        return state.withLock { state in
            let item = ScheduledSend(draftId: state.savedAgainAs ?? draftId ?? "d-later", atMs: atMs, subject: message.subject)
            state.scheduled.removeAll { $0.draftId == item.draftId }
            state.scheduled.append(item)
            state.queued.append((accountId, message))
            return item
        }
    }

    func scheduledSends(accountId: String) throws -> [ScheduledSend] {
        state.withLock { $0.scheduled }
    }

    func cancelScheduled(accountId: String, draftId: String) throws {
        try record("cancelScheduled \(draftId)", "cancelScheduled")
        state.withLock { $0.scheduled.removeAll { $0.draftId == draftId } }
    }

    func sendDueWithReport(accountId: String) throws -> [ScheduledReport] {
        try record("sendDue \(accountId)", "sendDueWithReport")
        return state.withLock { state in
            let reports = state.dueReports
            state.dueReports = []
            state.scheduled.removeAll { item in reports.contains { $0.draftId == item.draftId } }
            return reports
        }
    }

    func fileSentCopies(accountId: String) throws -> SentCopy? {
        try record("fileSentCopies \(accountId)", "fileSentCopies")
        return state.withLock { $0.filedCopies[accountId] }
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

    /// Rows of one sender's address, two or more, as the engine groups them.
    func senderGroups(accountId: String?, mailbox: Mailbox, options: GroupOptions, rows: [NimbraCore.ThreadRow]) -> [NimbraCore.SenderGroup] {
        state.withLock { $0.calls.append("senderGroups \(accountId ?? "all") \(mailbox) \(rows.count)") }
        var order: [String] = []
        var groups: [String: [NimbraCore.ThreadRow]] = [:]
        for row in rows where !(options.unreadOnly && !row.unread) {
            guard let sender = row.senderAddress else { continue }
            if groups[sender] == nil { order.append(sender) }
            groups[sender, default: []].append(row)
        }
        return order.compactMap { sender in
            let threads = groups[sender, default: []]
            return threads.count >= 2 ? NimbraCore.SenderGroup(sender: sender, threads: threads) : nil
        }
    }

    func senderThreads(accountId: String, mailbox: Mailbox, address: String, unreadOnly: Bool, page: String?) throws -> ThreadPage {
        state.withLock { $0.senderGate }?.wait()
        let asked = "\(accountId) \(page ?? "first")"
        try record("senderThreads \(asked)", "senderThreads")
        return state.withLock { $0.senderPages[asked] ?? ThreadPage(threads: [], nextPage: nil) }
    }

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

    func signatureFor(accountId: String, from: String?) -> SignatureInfo? {
        let list = signatures(accountId: accountId)
        guard let from, from.caseInsensitiveCompare(accounts().first { $0.id == accountId }?.email ?? "") != .orderedSame
        else { return list.first(where: \.isDefault) }
        let choice = aliasSignature(accountId: accountId, address: from)
        if choice.followsAccount { return list.first(where: \.isDefault) }
        return choice.signatureId.flatMap { id in list.first { $0.id == id } }
    }

    func aliasSignature(accountId: String, address: String) -> AliasSignatureChoice {
        state.withLock { $0.aliasSignatures[accountId]?[address.lowercased()] }
            ?? AliasSignatureChoice(followsAccount: true, signatureId: nil)
    }

    func setAliasSignature(accountId: String, address: String, followAccount: Bool, signatureId: String?) throws {
        try record("setAliasSignature \(address) \(followAccount ? "account" : signatureId ?? "none")", "setAliasSignature")
        state.withLock {
            $0.aliasSignatures[accountId, default: [:]][address.lowercased()] =
                followAccount ? nil : AliasSignatureChoice(followsAccount: false, signatureId: signatureId)
        }
    }

    func importGmailSignature(accountId: String, address: String) throws -> String {
        try record("importGmailSignature \(address)", "importGmailSignature")
        let id = try addSignature(accountId: accountId)
        let own = accounts().first { $0.id == accountId }?.email.caseInsensitiveCompare(address) == .orderedSame
        state.withLock { state in
            guard let index = state.accounts.firstIndex(where: { $0.id == accountId }) else { return }
            if own { state.accounts[index].gmailSignature = false }
            for alias in state.accounts[index].aliases.indices
            where state.accounts[index].aliases[alias].address.caseInsensitiveCompare(address) == .orderedSame {
                state.accounts[index].aliases[alias].gmailSignature = false
            }
        }
        if own {
            try setDefaultSignature(accountId: accountId, signatureId: id)
        } else {
            try setAliasSignature(accountId: accountId, address: address, followAccount: false, signatureId: id)
        }
        return id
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

    func setLabelColor(accountId: String, labelId: String, color: String?) throws -> NimbraCore.Label {
        try record("setLabelColor \(labelId) \(color ?? "none")", "setLabelColor")
        return try state.withLock { state in
            var list = state.labels[accountId, default: Self.travel]
            guard let index = list.firstIndex(where: { $0.id == labelId }) else { throw NimbraError.NotFound }
            list[index].color = color
            state.labels[accountId] = list
            return list[index]
        }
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
        // As the engine: out of the inbox, it waits no more.
        if from.isInboxLike { state.withLock { $0.held[accountId]?.removeAll { $0.id == threadId } } }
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

    // MARK: Push

    func registerPushDevice(server: PushServer, apnsToken: String, environment: PushEnvironment, gmailMode: GmailPushMode) throws {
        try record("registerPushDevice \(apnsToken)", "registerPushDevice")
        state.withLock { $0.pushDevices.append((server, apnsToken, environment)) }
    }

    func enablePush(accountId: String, target: PushTarget, existing: PushRegistration?) throws -> PushRegistration {
        try record("enablePush \(accountId)", "enablePush")
        state.withLock { $0.pushReplaced.append(existing) }
        return pushAnswer(accountId, target)
    }

    func renewPush(accountId: String, target: PushTarget, registration: PushRegistration) throws -> PushRegistration {
        try record("renewPush \(accountId)", "renewPush")
        return pushAnswer(accountId, target)
    }

    func disablePush(accountId: String, server: PushServer, registration: PushRegistration) throws {
        try record("disablePush \(accountId)", "disablePush")
    }

    private func pushAnswer(_ accountId: String, _ target: PushTarget) -> PushRegistration {
        state.withLock { state in
            state.pushTargets.append(target)
            let graph = state.accounts.first { $0.id == accountId }?.kind == .microsoft
            return state.pushAnswers[accountId] ?? PushRegistration(
                provider: graph ? .graph : .gmail, expiresAtMs: state.now + 7 * 86_400_000,
                cursor: graph ? nil : "h1", subscriptionId: graph ? "sub-\(accountId)" : nil
            )
        }
    }
}

/// Rows and accounts for the tests.
nonisolated enum Fixture {
    static let gmail = NimbraCore.Account(id: "g1", email: "ana@gmail.com", kind: .gmail, isDefault: true, aliases: [])
    static let imap = NimbraCore.Account(id: "i1", email: "ana@example.org", kind: .imap, isDefault: false, aliases: [])
    static let microsoft = NimbraCore.Account(id: "o1", email: "ana@outlook.com", kind: .microsoft, isDefault: false, aliases: [])

    /// `from`: the row's `senderAddress` (nil, as rows kept by core 0.1.0).
    static func row(
        _ id: String, unread: Bool = false, at seconds: Int64 = 1_800_000_000, labels: [String] = ["INBOX"], from: String? = nil,
        authenticity: Authenticity = .unknown
    ) -> NimbraCore.ThreadRow {
        NimbraCore.ThreadRow(
            id: id, accountId: nil, sender: "Ben", senderAddress: from, subject: "Subject \(id)", snippet: "Snippet", timestampMs: seconds * 1000,
            messageCount: 1, unread: unread, starred: false, labels: labels, participants: "", loaded: false,
            brandDomain: nil, authenticity: authenticity, hasAttachments: nil
        )
    }

    static let preferences = Preferences(
        notifications: true, originalView: true, loadImages: false, imagesFrom: [], darkEmails: true, markRead: .open,
        checkEverySeconds: 60, undoSendSeconds: 10, quoteReplies: true, badge: true, notificationSound: true,
        newestFirst: false, subjectOwnLine: true, textSize: .default, secureDns: true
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
    /// `contacts`: the Apple Contacts the test sets up, never the iPhone's; `appleContactsOn`
    /// starts their switch (off, as for everyone at first).
    static func app(
        _ engine: FakeEngine, oauth: OAuthConfig = oauth, contacts: FakeContactSource = FakeContactSource(), appleContactsOn: Bool = false
    ) -> AppModel {
        let app = AppModel(
            // A busy engine is tried again at once: the tests wait no real time.
            host: EngineHost(engine: engine, oauth: oauth, sleep: { _ in }), contacts: SystemContacts(source: contacts, isOn: appleContactsOn)
        )
        // MARK: Notifications
        // Never the real notification center, background scheduler or defaults.
        app.notifier = FakeNotifier()
        app.refreshScheduler = FakeRefreshScheduler()
        // The settings this iPhone keeps itself and the notification store share a suite, as
        // they share `.standard` in the app.
        let device = UserDefaults(suiteName: "tests.\(UUID().uuidString)")!
        app.deviceDefaults = device
        app.notificationStore = NotificationStore(defaults: device)
        app.placeStore = PlaceStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        app.spacePlaces = SpacePlaceStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        app.firstSyncStore = FirstSyncStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        // MARK: Push
        // Never the Keychain, the App Group or iOS's APNs registration.
        app.pushStore = PushStore(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!, secrets: MemorySecrets())
        app.notificationLedger = NotificationLedger(defaults: UserDefaults(suiteName: "tests.\(UUID().uuidString)")!)
        app.remoteRegistrar = FakeRemoteRegistrar()
        app.pushEnvironment = .sandbox
        app.gmailTopic = "projects/nimbra-test/topics/gmail-push"
        // Never the real network path: it is there at once.
        app.networkAvailable = { _ in }
        return app
    }
}
