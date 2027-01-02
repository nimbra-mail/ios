import Contacts
import Foundation
import NimbraCore
import Observation
import UIKit

/// The app's state, on the mail engine: who is signed in, the listings shown, their
/// counts, and how the connection is. One per app, in the environment.
///
/// Areas live in their own files as extensions: accounts and sign-in
/// (`AppModel+Accounts`), mailboxes and the inbox (`AppModel+Mailboxes`), thread actions
/// (`AppModel+Actions`), reading (`AppModel+Reading`) and staying current
/// (`AppModel+Refresh`). A new area adds its file the same way, and its stored state
/// here (an extension cannot store). `docs/architecture.md` has the layers.
@Observable
final class AppModel {
    enum Phase: Equatable {
        /// The engine is opening (the Keychain, the store).
        case launching
        /// No account on this device yet.
        case welcome
        case signedIn
    }

    var phase: Phase = .launching

    // MARK: Accounts

    /// Every account on this device, in the engine's order, those turned off too: for
    /// Settings, and for what an account keeps by its id. Anything that opens an account
    /// uses `accounts`.
    var allAccounts: [Account] = []
    /// The accounts turned on, in the engine's order. The engine refuses a call that opens
    /// one turned off, and keeps at least one on.
    var accounts: [Account] { allAccounts.filter { !$0.isOff } }
    /// The account the inbox shows. Another one starts at its whole Inbox.
    var accountID: Account.ID? {
        didSet {
            if accountID != oldValue { split = nil }
            keepPlace()
        }
    }
    /// Accounts whose sign-in is gone (`MailError.signedOut`): they need signing in again.
    var signedOut: Set<Account.ID> = [] {
        didSet {
            if !reconnecting.isEmpty, signedOut.isDisjoint(with: reconnecting) { reconnecting = [] }
        }
    }
    /// The accounts the Inbox lists to sign in to, from the first sign-in started there until
    /// the last one is done or the mail is opened without it (`SignInList`).
    var reconnecting: [Account.ID] = []
    /// Accounts being turned off or on: their switch waits.
    var switchingAccounts: Set<Account.ID> = []
    /// A sign-in is under way (the provider's page, then the engine finishing it).
    var isSigningIn = false

    // MARK: Spaces

    /// The Spaces, in the switcher's order; one alone holds every account (`AppModel+Spaces`).
    var spaces: [NimbraCore.Space] = []
    /// The id of the Space shown; empty without Spaces.
    var activeSpace = ""
    /// The accounts listed in the Space shown, in order, as the engine says; every account
    /// without Spaces.
    var spaceAccountIDs: [Account.ID] = []
    /// New mail's account in the Space shown, as the engine says; nil with none in it.
    var spaceDefaultAccountID: Account.ID?
    /// Where each Space was left, kept on this device for when it is shown again.
    @ObservationIgnored var spacePlaces = SpacePlaceStore()
    /// Bumped each time the Space shown or its accounts change (`spaceChanged`): an
    /// every-account load started before keeps nothing it brings, so one Space's All
    /// inboxes never shows in another.
    @ObservationIgnored var spaceGeneration = 0
    /// Bumped when rows become conversations or single messages (`forgetRows`): a listing
    /// started before keeps nothing it brings.
    @ObservationIgnored var rowsGeneration = 0

    // MARK: Mailboxes

    /// The inbox category picked; nil is the whole Inbox, the first chip and the one shown at
    /// first (02 · Inbox, as on the Mac). Shown while the inbox has it (`shownSplit`).
    var split: SplitCategory? {
        didSet { keepPlace() }
    }
    /// Where the inbox was left, kept across launches (`AppModel+Place`).
    @ObservationIgnored var placeStore = PlaceStore()
    /// The launch put the last place back: from then on, changes are kept.
    @ObservationIgnored var isPlaceRestored = false
    /// The listings loaded so far, by account and mailbox.
    var listings: [ListingKey: Listing] = [:]
    /// Group mail by sender (`AppModel+SenderGroups`): what open groups found, those whose
    /// sender has nothing older, the group on screen and what its menu asks.
    var groupSearches: [SenderGroupRef: SenderGroupSearch] = [:]
    /// The conversations each open group last listed: the one left of a group stays listed
    /// and can be selected.
    var groupRows: [SenderGroupRef: [MailThread]] = [:]
    var wholeGroups: Set<SenderGroupRef> = []
    var groupAsk: GroupAsk?
    var groupNeedsAccess: GroupAsk?
    var groupLabelling: LabelRequest?
    @ObservationIgnored var groupLabellingRef: SenderGroupRef?
    /// The group whose Delete forever waits for Google's sign-in, its question gone.
    @ObservationIgnored var groupSigningIn: SenderGroupRef?
    var openGroup: SenderGroupRef?
    /// Delete forever calls on their way: what they took off the lists may still come back.
    var deletingForever = 0
    @ObservationIgnored var groupCache: [ListingKey: (input: GroupInput, groups: [SenderThreads])] = [:]
    /// How each account's inbox is divided, as last read (`AppModel+Categories`).
    var categories: [Account.ID: InboxCategories] = [:]
    /// Threads that left a listing here and are kept out of what it brings back, until
    /// the server's listing agrees (`AppModel+Left`).
    @ObservationIgnored var left: [LeftListing] = []
    /// Accounts whose inbox is loading for the first time: nothing kept on this device and
    /// never listed here (`AppModel+FirstSync`).
    var firstSyncing: Set<Account.ID> = []
    /// The accounts whose inbox this device has listed once, kept across launches.
    @ObservationIgnored var firstSyncStore = FirstSyncStore()
    /// Each account's mailboxes in order, as the engine lists them.
    var mailboxes: [Account.ID: [MailboxEntry]] = [:]
    /// Unread threads by account, then label id ("INBOX", "CATEGORY_PERSONAL", a label's id).
    var unread: [Account.ID: [String: Int]] = [:]
    /// Each Microsoft account's shared mailboxes' folders, as its server last listed them
    /// (`refreshLabels`): the engine keeps them out of the account's own mailboxes.
    var sharedFolders: [Account.ID: [SharedFolder]] = [:]
    /// The tags and Proton Mail labels and folders of accounts with folders, as last listed
    /// (`refreshLabels`): deleting one keeps its mail.
    var labelsKeepingMail: [Account.ID: [String: LabelDeletion]] = [:]
    /// Threads snoozed or set as reminders, by account, soonest first.
    var snoozedThreads: [Account.ID: [MailThread]] = [:]
    /// Threads opened in full (their messages read), by id.
    var opened: [MailThread.ID: MailThread] = [:]
    /// The last search's results.
    var searchResults: [MailThread] = []
    var isSearching = false
    /// A search asked for from elsewhere (Find related), for Search to run: it opens with it,
    /// or takes it in while open.
    var searchRequest: SearchRequest?
    /// The one account Search is narrowed to: a Find related search's, or the one picked
    /// among those searched. Nil: the account shown, or every one from All inboxes.
    var searchAccount: Account.ID?
    /// All accounts was picked in Search, where one account alone is shown.
    var searchesAllAccounts = false
    /// The accounts the last search could not ask: their mail is missing from its results.
    var searchFailed: Set<Account.ID> = []
    /// The last searches gone through with, newest first (`AppModel+RecentSearches`).
    var recentSearches: [RecentSearch] = []
    @ObservationIgnored var recentSearchStore = KeptList<RecentSearch>.app("RecentSearches")
    /// What Search shows before anything is typed (`AppModel+SearchHub`).
    var searchHub = SearchHub()
    @ObservationIgnored var readMailStore = KeptList<ReadMail>.app("ReadMail")
    @ObservationIgnored var loadedReadMail: [ReadMail]?
    /// Accounts whose Sent mail was brought up to date for Search's people this run.
    @ObservationIgnored var sentAsked: Set<Account.ID> = []
    /// Goes up as mail kept here is erased: what was being read for the hub is dropped.
    @ObservationIgnored var hubEpoch = 0
    /// What the hub is asking the servers.
    @ObservationIgnored var hubCalls: [UUID: Task<Void, Never>] = [:]
    /// The rows of mail read before that no list here has, as the server last gave them.
    @ObservationIgnored var readRows: [MailThread.ID: MailThread] = [:]
    /// The add-account sheet, while it is up.
    var addingAccount: AddAccountStart?

    // MARK: Gatekeeper

    /// The mail that waits for an answer to its sender, newest first, in the accounts of the
    /// Space shown (`AppModel+Gatekeeper`).
    var waitingMail: [MailThread] = []
    /// Bumped by each read of it and each answer: an older read keeps nothing it brings.
    @ObservationIgnored var waitingRevision = 0
    /// Senders whose answer is on its way to the engine: they no longer show as waiting.
    @ObservationIgnored var answeringSenders: Set<WaitingSender> = []
    /// When the last answer was tapped: a second tap right after it is not one (`GatekeeperPlace`).
    @ObservationIgnored var lastAnswerTap: Date?
    /// The answers the toast up speaks for, by its id: one given meanwhile joins them.
    @ObservationIgnored var answerNotice: (toast: Toast.ID, answers: [SenderAnswer])?
    /// Bumped once an answer, its Undo or a switch is done: an inbox refresh that started before
    /// it lists the inbox again (`inboxRefreshed`).
    @ObservationIgnored var gatekeeperGeneration = 0
    /// The accounts whose Gatekeeper is on, as last read or set, and those being changed.
    var gatekeeperOn: Set<Account.ID> = []
    var changingGatekeeper: Set<Account.ID> = []
    /// The accounts whose Gatekeeper could not be read: on, as far as push goes.
    var gatekeeperUnknown: Set<Account.ID> = []

    // MARK: Templates

    /// The mail templates, in the order they were made: one list for every account and Space
    /// (`AppModel+Templates`).
    var templates: [SavedTemplate] = []
    /// Bumped by each read of them: an older read keeps nothing it brings.
    @ObservationIgnored var templatesRevision = 0

    // MARK: Compose

    /// The message being written, while the composer is up (`AppModel+Compose`).
    var composer: Composer?
    /// The toast floating over the tab bar (Undo send, offline, sent), while it is up.
    var toast: Toast?
    /// The toasts of messages still in their undo time that a newer one took the place of,
    /// oldest first. Each comes back as `toast` when the newer one goes.
    var heldSendToasts: [Toast] = []
    /// The undo the toast up offers (`show(_:undo:)`), by its action's id.
    @ObservationIgnored var toastUndos: [UUID: @MainActor () async -> Void] = [:]

    // MARK: Selection

    /// Threads picked in a list to act on together, while selecting (`AppModel+Selection`).
    var selection: ThreadSelection?
    /// Actions on many conversations, one after another: the last one started
    /// (`AppModel+BulkActions`).
    @ObservationIgnored var bulkTail: Task<Void, Never>?
    /// Those running or waiting their turn, by id, and those asked to stop.
    @ObservationIgnored var bulkRuns: [UUID: Task<BulkResult, Never>] = [:]
    @ObservationIgnored var bulkStops: Set<UUID> = []
    /// Those whose Undo was tapped while they ran: undone as soon as they stop.
    @ObservationIgnored var bulkUndoAsked: Set<UUID> = []
    /// Threads sent to the server in one call, at most (the engine's advice: a few hundred).
    @ObservationIgnored var bulkBatchSize = 100
    /// Lists being marked as read (`AppModel+MarkAllRead`).
    @ObservationIgnored var markingAllRead: [ListingKey: MarkAllReadRun] = [:]
    /// Labels whose unread count here is newer than the one kept on the device, by account,
    /// until the next check for mail (`AppModel+MarkAllRead`).
    @ObservationIgnored var newerCounts: [Account.ID: Set<String>] = [:]
    /// Pending draft saves, by composer (debounced; `AppModel+Compose`).
    @ObservationIgnored var draftSaves: [Composer.ID: Task<Void, Never>] = [:]
    /// Composers closed whose last save is not done, by closing (`close`).
    @ObservationIgnored var closingComposers: [UUID: Composer] = [:]
    /// Scheduled drafts being discarded: not sent on their way out (`discard`).
    @ObservationIgnored var discardingComposers: [Composer] = []
    /// Closed composers whose save failed (they cannot be protected as they ask, offline, their
    /// account being turned off): kept so nothing written is lost, and shown again once
    /// nothing else is written and Settings is closed (`keepUnsaved`, `turnAccountOff`).
    @ObservationIgnored var unsavedComposers: [Composer] = []
    /// Closed messages kept on this iPhone until they can be saved to Drafts, and where they
    /// are on disk (`AppModel+HeldDrafts`).
    @ObservationIgnored var heldDrafts: [Composer] = []
    @ObservationIgnored var heldDraftStore = HeldDraftStore.app
    /// Those an earlier run was still writing, until one is offered (`offerKept`).
    @ObservationIgnored var keptOpen: [Composer] = []
    /// What is on disk from before is an earlier run's (`HeldDraftStore.removeLeftovers`).
    @ObservationIgnored var launchedAt = Date.now
    /// What earlier runs kept was all read.
    @ObservationIgnored var areHeldDraftsRestored = false
    /// Drafts saved here, by every thread Drafts may list them under: Gmail puts a draft
    /// that is not a reply in a new thread at every save, so its row opens it by its draft
    /// id, which stays the same (`AppModel+ComposeHooks.openDraft`).
    @ObservationIgnored var savedDrafts: [MailThread.ID: String] = [:]
    /// Accounts whose contacts were learnt this run (`learnContacts`), or that stopped.
    @ObservationIgnored var contactsLearnt: Set<Account.ID> = []
    /// The time, and waiting: the system's, or a test's.
    @ObservationIgnored var clock: AppClock = .system
    /// Returns once the device has a network (`NetworkPath`), woken toward the given
    /// servers (`NetworkPath.wake`); the tests do not wait.
    @ObservationIgnored var networkAvailable: @Sendable ([String]) async -> Void = { hosts in
        await NetworkPath.available()
        await NetworkPath.wake(hosts)
    }

    // MARK: Sending

    /// Messages on their way: held for their undo time, then handed to the server
    /// (`AppModel+Sending`).
    var outbox: [OutboxItem] = []
    /// Messages waiting for the connection, by account (the engine's `pending_work`).
    var waitingMessages: [Account.ID: Int] = [:]
    /// Changes (Done, star…) waiting for the connection, by account.
    var queuedChanges: [Account.ID: Int] = [:]
    /// Send later, by account, soonest first.
    var scheduledSends: [Account.ID: [ScheduledSend]] = [:]
    /// The Send later messages being sent now, moved or taken off (`AppModel+Scheduled`).
    var changingScheduled: Set<ScheduledItem.ID> = []
    /// Who each Send later message is to and what it says, read from its draft for the
    /// Scheduled list (`loadScheduledPreviews`).
    var scheduledPreviews: [ScheduledItem.ID: ScheduledPreview] = [:]
    /// Send later messages that were due and cannot be protected as they ask, to tell of
    /// (`AppModel+HeldSends`).
    var heldSends: [HeldSend] = []
    /// Accounts whose earlier run's unsent mail was picked up (`unsent`) in this run.
    @ObservationIgnored var pickedUp: Set<Account.ID> = []
    /// When each IMAP account last filed the Sent copies it kept (`fileSentCopies`), and
    /// the accounts filing them now (`AppModel+SentCopies`).
    @ObservationIgnored var sentCopiesTried: [Account.ID: Date] = [:]
    @ObservationIgnored var filingSentCopies: Set<Account.ID> = []

    // MARK: Reading

    /// What reading follows from Preferences, read again each time a thread opens.
    var readingOptions = ReadingOptions()
    /// Threads whose messages could not be read (offline, gone): the thread offers to try again.
    var unreadable: Set<MailThread.ID> = []
    /// Why each unreadable thread could not be read, in the engine's words, when it was not
    /// the connection.
    var unreadableReasons: [MailThread.ID: String] = [:]
    /// Threads marked unread while open: they are not marked read again until opened again.
    var keptUnread: Set<MailThread.ID> = []
    /// Messages whose remote images the person asked for, by message id, this session.
    var imagesAllowed: Set<Message.ID> = []
    /// Messages shown in the other view than Preferences say (original or reader), this session.
    var otherView: Set<Message.ID> = []
    /// Conversations whose images the reader shows otherwise than Preferences say (Show
    /// images, or Hide images), this session (`readerImagesShown`).
    var readerImagesFlipped: Set<MailThread.ID> = []
    /// Remote images fetched this session, by address.
    @ObservationIgnored var remoteImages: [String: Data] = [:]
    /// The mailbox listed last (the inbox, or a list in Mailboxes): where an opened
    /// thread's neighbours are.
    @ObservationIgnored var lastShown: ListingKey?
    /// The thread an open page went on to from the one it was opened on (`ThreadReader`), for
    /// another layout to take up: the page's own path keeps the first one.
    @ObservationIgnored var steppedThread: (from: MailThread.ID, to: MailThread.ID)?
    /// The neighbours of the open thread being read ahead (`prepareNeighbours`).
    @ObservationIgnored var preparing: Task<Void, Never>?
    /// The inbox's newest threads being read ahead (`readInboxAhead`).
    @ObservationIgnored var readingAhead: Task<Void, Never>?
    /// Waits before an opened thread counts as read; the tests wait on their own clock.
    @ObservationIgnored var readingSleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    // MARK: Settings

    /// The Settings sheet, while it is up.
    var showsSettings = false
    /// Add account was picked in Settings: the sheet opens once Settings has closed.
    var addsAccountAfterSettings = false
    /// The engine's preferences, as last read or set (`loadPreferences`).
    var preferences = Preferences.standard
    /// Each account's signatures, as last read (`loadSignatures`).
    var signatures: [Account.ID: [SignatureInfo]] = [:]

    // MARK: Keys and certificates (`AppModel+Keys`)

    /// What each account signs and encrypts with, as last read (`loadKeys`): nothing secret.
    var accountKeys: [Account.ID: AccountKeys] = [:]
    /// Why an account's keys could not be read, in words: it is never shown as one without.
    var keysRefused: [Account.ID: String] = [:]
    /// People's OpenPGP keys, the accounts' own aside; nil until read (`loadKeyBook`).
    var keyBook: [KnownOpenPgpKey]?

    // MARK: Mailboxes · All inboxes, labels, blocking, search

    /// Total threads by account, then label id ("DRAFT" for Drafts' count).
    var totals: [Account.ID: [String: Int]] = [:]
    /// Snoozed threads and reminders by account, as the engine keeps them (its own list).
    var snoozes: [Account.ID: [SnoozedThread]] = [:]
    /// Each account's blocked addresses.
    var blockedSenders: [Account.ID: [String]] = [:]
    /// Each account's filters, in the order they run (`AppModel+Filters`); nil until read.
    var filters: [Account.ID: [MailFilter]] = [:]
    /// The accounts whose filters could not be read the last time: they may have some.
    @ObservationIgnored var unreadableFilters: Set<Account.ID> = []
    /// The accounts whose mail that arrived while Nimbra was closed was filtered, this run.
    @ObservationIgnored var sweptFilters: Set<Account.ID> = []
    /// The sweep under way.
    @ObservationIgnored var filterSweep: Task<Void, Never>?
    /// Where the last search's next page starts in each account that has one.
    var searchNextPages: [Account.ID: String] = [:]
    /// The last search, counted: what an earlier one finds is dropped.
    @ObservationIgnored var searchRun = 0
    /// The search under way (the server's results are on the way).
    var isFinding = false
    /// How many of each account's threads an every-account mailbox lists (Starred, Sent…),
    /// growing a page at a time as All inboxes does.
    @ObservationIgnored var everyPerAccount: [Mailbox: UInt32] = [:]
    /// Ordering and coverage of each account's latest merged-inbox response.
    @ObservationIgnored var allInboxesRevision = 0
    @ObservationIgnored var allInboxesParts: [Account.ID: AllInboxesPart] = [:]
    /// Where each account's next page starts in an every-account list of messages, for those
    /// that have more (`AppModel+Messages`).
    @ObservationIgnored var everyMessagesNext: [Mailbox: [Account.ID: String]] = [:]

    // MARK: Mailboxes · paperclips (`AppModel+AttachmentFlags`)

    /// The listing whose Gmail rows each account's paperclips are asked for next.
    @ObservationIgnored var filesWanted: [Account.ID: ListingKey] = [:]
    /// The asking under way, one per account.
    @ObservationIgnored var filesAsking: [Account.ID: Task<Void, Never>] = [:]
    /// What was asked, and what came back, by row at its date: a thread that changes is
    /// asked about again, and a row listed again keeps its answer.
    @ObservationIgnored var filesAsked: [FilesAsked: Bool?] = [:]
    /// Mailboxes shows every account's mailboxes: All inboxes is the one selected there.
    /// Kept across launches with the account and category.
    var showsEveryAccount = false {
        didSet {
            keepPlace()
            guard inboxFollowsMailboxes, showsEveryAccount != oldValue, phase == .signedIn else { return }
            Task { await showInbox() }
        }
    }
    /// The Inbox tab shows what Mailboxes does, one account or all of them (`showAccount`):
    /// the iPhone's, set by its layout. Every account's to begin with.
    var inboxFollowsMailboxes = false {
        didSet {
            // The one account picked stays the one shown as a Duo unfolds.
            if !inboxFollowsMailboxes, oldValue, !showsEveryAccount, spaceAccounts.count > 1 { inboxMergesAccounts = false }
            guard inboxFollowsMailboxes, !oldValue, !hasFollowedMailboxes else { return }
            hasFollowedMailboxes = true
            if spaceAccounts.count > 1 { showsEveryAccount = true }
        }
    }
    @ObservationIgnored private var hasFollowedMailboxes = false
    /// The signed-out accounts' sheet is up (`SignedOutCard`), and shows the alert itself.
    var showsSignInSheet = false
    /// The Inbox tab lists every account's inbox (the iPhone's, set by its layout); the
    /// iPad's lists the account picked, with All inboxes beside it in the sidebar.
    var inboxMergesAccounts = false {
        didSet {
            guard inboxMergesAccounts != oldValue, phase == .signedIn else { return }
            Task { await showInbox() }
        }
    }
    /// The inbox lists every thread, or only the unread ones (02 · Inbox · Unread).
    var inboxFilter: InboxFilter = .all
    /// Each account's picture as shown (`AppModel+AccountPictures`), decoded once off the
    /// main actor.
    var accountPhotos: [Account.ID: UIImage] = [:]
    /// Accounts whose photo was asked of the provider in this run.
    @ObservationIgnored var photosAsked: Set<Account.ID> = []
    /// Accounts with a picture the user chose (Settings › Accounts offers to remove it).
    var chosenPictures: Set<Account.ID> = []
    /// Microsoft accounts signed in before Nimbra asked for the photo: "Sign in again".
    var photosNotAllowed: Set<Account.ID> = []
    /// An account picture is being chosen or removed.
    var isChangingPicture = false
    /// The mail kept on this iPhone is being cleared (Settings › Privacy).
    var isClearingKeptMail = false
    /// What each account takes on this iPhone, in bytes (Settings › an account › Storage).
    var accountStorage: [Account.ID: UInt64] = [:]
    /// Accounts whose kept mail is being cleared.
    var clearingAccounts: Set<Account.ID> = []
    /// A settings backup is being made, read or imported (Settings › Backup).
    var isBackingUp = false
    /// Where senders' pictures come from, in order, each on or off, as last read or set.
    var avatarSources: [AvatarSource] = []
    /// The sources' last write, so writes reach the engine in the order they were made.
    @ObservationIgnored var avatarSourcesWrite: Task<Bool, Never>?
    @ObservationIgnored var avatarSourcesEdits = 0
    /// Senders' pictures for the avatars on screen.
    let pictures = SenderPictures()
    /// The colours picked behind people's initials (`AvatarColors`).
    let avatarColors = AvatarColors()

    // MARK: Links

    /// The email link being looked for (`openMessageLink`).
    @ObservationIgnored var openingLink: Task<Void, Never>?
    /// The link that started the app, until its accounts are listed.
    @ObservationIgnored var waitingLink: URL?

    // MARK: People

    /// The people Search offers for what is typed (`AppModel+People`).
    var people: [FoundPerson] = []

    // MARK: Connection

    /// The last engine call could not reach a server. Cleared by the next that does.
    var isOffline = false {
        didSet { if !isOffline { isOfflineConfirmed = false } }
    }
    /// Whether the device has a network, as iOS says (`followNetwork`); true until it
    /// says otherwise.
    var hasNetwork = true
    /// Still offline after the quick retries (`stayCurrent`), although the device has a
    /// network: the servers really cannot be reached.
    var isOfflineConfirmed = false
    /// Offline as the Inbox shows it: the device has no network, or the retries kept
    /// failing. A call that fails while iOS is still handing the app its network (at
    /// launch, back in front) is not shown.
    var showsOffline: Bool { isOffline && (!hasNetwork || isOfflineConfirmed) }
    /// What a person did that did not work, for an alert.
    var alert: MailError?

    // MARK: Notifications

    /// Whether iOS lets Nimbra notify (read again each time the app comes to the front).
    var notificationPermission: NotificationPermission = .notAsked
    /// 16 · Ask is up: the first new mail came while Nimbra had never asked.
    var isAskingForNotifications = false
    /// Accounts whose new mail and snoozes do not notify (the per-account switches, which
    /// the engine keeps).
    var notificationsMuted: Set<Account.ID> { Set(allAccounts.filter(\.isMuted).map(\.id)) }
    /// The sound a notification plays (Settings › Notifications › Notification sound).
    var notificationSoundOption: NotificationSoundOption = .nimbraChime
    /// The thread a tapped notification opens, until the Inbox has pushed it (`InboxView`).
    var notifiedThread: NotifiedThread?
    /// The notification center, iOS's background refresh, and what the app keeps about
    /// notifications. Tests set fakes.
    @ObservationIgnored var notifier: any Notifier = SystemNotifier()
    @ObservationIgnored var refreshScheduler: any RefreshScheduler = SystemRefreshScheduler()
    @ObservationIgnored var notificationStore = NotificationStore()
    /// Where the settings this iPhone keeps itself live (`DevicePreferences`), for the
    /// backup: the screens' `@AppStorage`, and the notification store's too. Tests set a
    /// suite of their own, the same as `notificationStore`'s.
    @ObservationIgnored var deviceDefaults = UserDefaults.standard
    /// The app is in front (`RootView`): what it has to say is said there.
    @ObservationIgnored var isInFront = false
    /// Checks read and advance each account's notification cursor one at a time.
    @ObservationIgnored var mailCheckGates: [Account.ID: MailCheckGate] = [:]
    var isCheckingMail: Bool { mailCheckGates.values.contains(where: \.isHeld) }
    /// When each account's inbox was last brought up to date (its start): what it lists as
    /// read is the truth for notifications shown before then (`withdrawReadNotifications`).
    @ObservationIgnored var inboxCurrentSince: [Account.ID: Date] = [:]
    /// When a check for mail last found a change in each account, for the widgets
    /// (`listChangedInboxes`).
    @ObservationIgnored var inboxChangedSince: [Account.ID: Date] = [:]

    // MARK: Widgets

    /// What the Home Screen widgets show (`AppModel+Widgets`). Tests keep it in memory.
    @ObservationIgnored var widgetStore = WidgetStore.system
    /// Goes up with each look at what they show: an older one keeps nothing it brings.
    @ObservationIgnored var widgetRevision = 0
    /// Conversations done from a widget that this app is archiving now.
    @ObservationIgnored var widgetPressesUnderWay: Set<WidgetSnapshot.Conversation.ID> = []
    /// Conversations back in a list since they left it: the widgets show them again.
    @ObservationIgnored var widgetReturns: Set<MailThread.ID> = []
    /// The preferences were read since the app started: until then they are the defaults.
    @ObservationIgnored var hasReadPreferences = false
    /// Goes up when a widget's tap asks for the inbox, whatever is open.
    var asksForInbox = 0

    // MARK: Push

    /// Accounts signed in before Nimbra asked for push: they stay on the background
    /// refresh until signed in again (`AppModel+Push`).
    var pushNeedsConsent: Set<Account.ID> = []
    /// The push server's device, accounts and hints; iOS's token; the ledger of what the
    /// extension showed. Tests set fakes.
    @ObservationIgnored var pushStore = PushStore()
    @ObservationIgnored var remoteRegistrar: any RemoteRegistrar = SystemRemoteRegistrar()
    @ObservationIgnored var notificationLedger = NotificationLedger()
    @ObservationIgnored var pushEnvironment: PushEnvironment = PushEnvironmentReader.current
    @ObservationIgnored var gmailTopic: String? = PushConfig.bundledGmailTopic
    /// The APNs token iOS gave this run, in hex.
    @ObservationIgnored var apnsToken: String?
    /// iOS was asked for the token this run.
    @ObservationIgnored var pushRequested = false
    /// A push sync is running: another one would register twice.
    @ObservationIgnored var isSyncingPush = false
    /// The engine being opened, so the launch and a notification's action open it once.
    @ObservationIgnored private var opening: Task<Result<EngineHost, MailError>, Never>?

    /// The engine, once it is open. Set once, by `start`.
    @ObservationIgnored private(set) var host: EngineHost?
    /// Makes the engine at launch: the real one, or the sample one for the demo.
    @ObservationIgnored private let makeHost: @Sendable () async throws(MailError) -> EngineHost

    /// Apple Contacts, handed to the engine while the user has it on (`AppModel+SystemContacts`).
    let systemContacts: SystemContacts

    /// An app on the real engine, opened by `start`.
    init() {
        makeHost = { () async throws(MailError) -> EngineHost in try await EngineHost.start() }
        systemContacts = SystemContacts(source: DeviceContacts(), defaults: .standard)
        followSystemContacts()
    }

    /// An app on an engine already made (`SampleEngine`, a test's fake), with the demo's
    /// contacts unless a test hands its own: never the iPhone's.
    init(host: EngineHost, contacts: SystemContacts = SystemContacts(source: SampleContactSource())) {
        self.host = host
        makeHost = { host }
        systemContacts = contacts
        // Nothing of it in the app's own folder; a test hands one of its own.
        heldDraftStore = .nowhere
        recentSearchStore = .nowhere
        readMailStore = .nowhere
        pictures.attach(host)
        avatarColors.attach(host)
        systemContacts.attach(host)
        followSystemContacts()
    }

    /// The sample mail, signed in or at Welcome: previews and the demo launch.
    /// `appleContacts`: the demo's Apple Contacts (`-AppleContacts on|denied|failed`), off
    /// by default as for everyone. `firstSync`: nothing kept yet, and the first listing
    /// held a while (`-FirstSync YES`, the first-sync card).
    /// `spaces`: the desktop sample's three Spaces over a third account (`-SampleSpaces YES`).
    /// `gatekeeper`: on for the work account, with four people waiting (`-Gatekeeper YES`).
    /// `templates`: the mail templates it has, none with `-Templates none`.
    static func sample(
        signedIn: Bool = true, offline: Bool = false, signedOut: Set<Account.ID> = [], appleContacts: SampleContactSource.Demo = .off,
        firstSync: Bool = false, spaces: Bool = false, gatekeeper: Bool = false, templates: [MailTemplate] = SampleData.templates
    ) -> AppModel {
        let spaced = signedIn && spaces
        let accounts = spaced ? SampleData.spaced : signedIn ? SampleData.accounts : []
        let engine = SampleEngine(accounts: accounts, offline: offline, signedOut: signedOut, firstSync: firstSync, templates: templates)
        if spaced { engine.makeSampleSpaces() }
        if signedIn, gatekeeper { try? engine.setScreener(accountId: SampleData.work.id, on: true) }
        let contacts = SystemContacts(source: SampleContactSource(demo: appleContacts), isOn: appleContacts.isOn)
        let app = AppModel(host: EngineHost(engine: engine, oauth: .bundled), contacts: contacts)
        app.placeStore = .nowhere
        app.spacePlaces = .nowhere
        app.firstSyncStore = .nowhere
        app.widgetStore = .inMemory
        // MARK: Push: the sample accounts are not pushed; nothing in the Keychain.
        app.pushStore = PushStore(defaults: UserDefaults(suiteName: "sample.push") ?? .standard, secrets: MemorySecrets())
        app.notificationLedger = NotificationLedger(defaults: UserDefaults(suiteName: "sample.push") ?? .standard)
        app.phase = signedIn ? .signedIn : .welcome
        if signedIn { app.accountID = SampleData.work.id }
        return app
    }

    /// Opens the engine, lists the accounts and shows the inbox from the device, then
    /// brings it up to date.
    func start() async {
        do throws(MailError) {
            try await openEngine()
        } catch {
            alert = error
            phase = .welcome
            waitingLink = nil
            return
        }
        let place = restoreAccount()
        // Whether the lists are of conversations or of messages.
        await loadPreferences()
        await reloadAccounts()
        await restoreHeldDrafts()
        phase = accounts.isEmpty ? .welcome : .signedIn
        // Gmail's Send mail as addresses and JMAP identities, for From, while the inbox comes up.
        Task { await refreshListedAliases() }
        restoreSplit(place)
        openWaitingLink()
        await showInbox()
    }

    /// Opens the engine once, however many ask at the same time: the launch, and a
    /// notification's action or a background refresh when iOS starts the app for one.
    func openEngine() async throws(MailError) {
        if host != nil { return }
        let task = opening ?? Task { [makeHost] () async -> Result<EngineHost, MailError> in
            do throws(MailError) {
                return .success(try await makeHost())
            } catch {
                return .failure(error)
            }
        }
        opening = task
        let result = await task.value
        opening = nil
        switch result {
        case .success(let opened):
            if host == nil {
                host = opened
                pictures.attach(opened)
                avatarColors.attach(opened)
                systemContacts.attach(opened)
            }
        case .failure(let error): throw error
        }
    }

    /// Runs engine calls for an account; a failure updates the connection state and the
    /// accounts that need signing in again (`handle`). `report` shows a failure in an
    /// alert: for what a person did, not for background refreshes. Nil when it failed.
    /// A call that reached the server says so with `reached`.
    @discardableResult
    func engine<T: Sendable>(
        for account: Account.ID? = nil,
        report: Bool = false,
        work: @escaping @Sendable (any MailEngine) throws -> T
    ) async -> T? {
        guard let host else { return nil }
        do throws(MailError) {
            return try await host.call(work)
        } catch {
            handle(error, account: account, report: report)
            return nil
        }
    }

    /// A call reached the account's server: online, and signed in.
    func reached(_ account: Account.ID) {
        isOffline = false
        signedOut.remove(account)
    }

    /// Takes a failure in: the connection, a sign-in that is gone, or an alert.
    func handle(_ error: MailError, account: Account.ID?, report: Bool) {
        PushLog.logger.notice("engine error: \(error.logKind, privacy: .public)")
        switch error {
        case .offline:
            isOffline = true
            // Offline is shown as a state, never as an alert.
            return
        case .signedOut(let id), .needsAppPassword(let id, _):
            // The engine names the account; nil is an address being added, not one listed.
            if let id = id.flatMap({ id in accounts.contains { $0.id == id } ? id : nil }) ?? account {
                signedOut.insert(id)
            }
        default:
            break
        }
        if report { alert = error }
    }
}

/// A mailbox of an account.
nonisolated struct ListingKey: Hashable, Sendable {
    let account: Account.ID
    let mailbox: Mailbox
}

/// A mailbox's threads as far as they are listed.
nonisolated struct Listing: Equatable, Sendable {
    var threads: [MailThread] = []
    /// Where the next page starts, when there is one (`loadMore`).
    var nextPage: String?
    /// Brought up to date at least once since launch.
    var isFresh = false
    /// What the device kept is the mailbox as it was last listed, so an empty one is
    /// known to be empty (an inbox the device has listed before), before it is brought
    /// up to date.
    var isKept = false
    /// Listed: up to date, or as kept from the last listing. Until then an empty list is
    /// still coming (loading rows), after it is empty (Inbox zero).
    var isListed: Bool { isFresh || isKept }
    var isRefreshing = false
    var isLoadingMore = false
    /// Never listed, and it could not be now: messages listed one by one are not kept on the
    /// device, so there is nothing to show.
    var isUnavailable = false
}
