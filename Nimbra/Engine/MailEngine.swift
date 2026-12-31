import Foundation
import NimbraCore

/// The engine calls the app makes, as `NimbraCore.Engine` declares them. Every one blocks
/// (disk, Keychain or network, as each `Engine` method's doc says): call them only through
/// `EngineHost.call`, never on the main actor.
///
/// The app depends on this protocol rather than on `Engine`, so previews, the demo launch
/// and tests run on `SampleEngine` or a fake, and the compiler says which of them lacks a
/// call that a feature starts to use. To use another engine call: add its exact signature
/// here (copy it from `NimbraCore.swift`), then give `SampleEngine` and the test fake an
/// answer for it. `Engine` conforms on its own.
nonisolated protocol MailEngine: AnyObject, Sendable {
    // MARK: Setup

    /// Writes what is waiting, for a few seconds at most. Disk.
    func flush() -> Bool
    /// Seconds between two checks for mail, from Preferences.
    func checkIntervalSeconds() -> UInt32
    /// A watch on the account's server for live updates. Disk and Keychain (it connects).
    func changeWatch(accountId: String) throws -> any ChangeWatchProtocol

    // MARK: Accounts

    func accounts() -> [NimbraCore.Account]
    func setDefaultAccount(accountId: String) throws
    /// Disk and Keychain.
    func removeAccount(accountId: String) throws
    func beginGoogleSignIn(redirectUri: String, accountId: String?, fullAccess: Bool) throws -> SignInRequest
    /// Network.
    func finishGoogleSignIn(requestId: String, callbackUrl: String) throws -> NimbraCore.Account
    func beginMicrosoftSignIn(redirectUri: String, accountId: String?, hint: String?) throws -> SignInRequest
    /// Network.
    func finishMicrosoftSignIn(requestId: String, callbackUrl: String) throws -> NimbraCore.Account
    func cancelSignIn(requestId: String)
    /// Network.
    func discoverServers(email: String) throws -> Discovery
    /// Network.
    func addImapAccount(email: String, servers: MailServers, password: String) throws -> NimbraCore.Account
    /// Signs in again an account with its own servers with a new password, checked with
    /// both servers; refused, it is `SignedOut` and the old one stays. Network.
    func updateImapPassword(accountId: String, password: String) throws -> NimbraCore.Account
    /// Where an address's JMAP session is: Fastmail's for its own domains and for a domain
    /// whose mail Fastmail runs, else the domain's own `.well-known/jmap`, then
    /// `mail.{domain}`'s. Nil when there is none: then IMAP is the way in. Network (an MX
    /// lookup and up to two HTTPS requests; none for Fastmail's own domains).
    func discoverJmap(email: String) throws -> JmapDiscovery?
    /// Adds a JMAP account with an API token, once the token opens the session, may read
    /// and send mail and sends as `email`. A refused token is `Invalid` with what to do,
    /// and nothing is kept. The token goes to the Keychain. Network, then Keychain and disk.
    func addJmapAccount(email: String, sessionUrl: String, token: String) throws -> NimbraCore.Account
    /// Adds a JMAP account on a server other than Fastmail's with its password, signed in
    /// as `login` (the address when nil); with no login, a refused password shaped like an
    /// API key is tried as one (Stalwart's). Checked as `addJmapAccount` checks a token; the
    /// password goes to the Keychain. Network, then Keychain and disk.
    func addJmapPasswordAccount(email: String, sessionUrl: String, password: String, login: String?) throws -> NimbraCore.Account
    /// Signs in again a JMAP account with a new API token (Fastmail's), or the password or an
    /// API key (any other server), checked as adding it was; refused, it is `Invalid` and the old one stays. Network, then Keychain
    /// and disk.
    func updateJmapToken(accountId: String, token: String) throws -> NimbraCore.Account
    /// Moves an account to another place in every list of accounts (`to` is its place after
    /// the move; past the end is last). The default account stays the default. Disk.
    func moveAccount(accountId: String, to: UInt32) throws
    /// The account's picture as shown, to show at once: the one the user chose, else the
    /// provider's photo, else the photo on the user's own card in Apple Contacts, else its
    /// Gravatar while that source is on. Disk.
    func keptAccountPhoto(accountId: String) throws -> Data?
    /// Asks the provider for the account's profile photo and keeps the answer (Gravatar
    /// when the provider and the card have none and the source is on). Network.
    func accountPhoto(accountId: String) throws -> AccountPhoto
    /// Keeps a picture the user chose for the account, in its encrypted store, never sent
    /// anywhere: a PNG, JPEG, GIF or WebP of 32 to 2048 pixels a side and at most 1 MB
    /// (anything else is `Invalid`). Disk.
    func setAccountPicture(accountId: String, bytes: Data) throws -> ImageKind
    /// Forgets the picture the user chose. Disk.
    func clearAccountPicture(accountId: String) throws
    /// The picture the user chose, nil when there is none. Disk.
    func chosenAccountPicture(accountId: String) throws -> Data?
    /// Adds an address the account sends from, with the name it is sent with (may be
    /// empty). Refused (`Invalid`, with words to show) when it is not an email address, is
    /// the account's own, or is one of its aliases already. Disk.
    func addAlias(accountId: String, address: String, name: String) throws
    /// Takes an alias off the account. A Gmail one comes back while Gmail lists it. Disk.
    func removeAlias(accountId: String, address: String) throws
    /// Gmail's verified "Send mail as" addresses as the account's aliases (typed ones
    /// stay); other providers list none. The account's aliases after it. Network (Gmail).
    func refreshAliases(accountId: String) throws -> [NimbraCore.Alias]
    /// The addresses put in the Bcc of every message from the account (by the composer, not
    /// the engine). What is not an address, or is there twice, is left out; the list kept. Disk.
    func setAlwaysBcc(accountId: String, addresses: [String]) throws -> [String]
    /// Stops using an account: every call that opens it is refused until it is turned on.
    /// False when it is the last one on, or off already. `Invalid` while a message from it
    /// is being sent. Disk.
    func turnAccountOff(accountId: String) throws -> Bool
    /// False when it was on already. Disk.
    func turnAccountOn(accountId: String) throws -> Bool
    /// A muted account still syncs, but notifies about nothing. Disk.
    func muteAccount(accountId: String, muted: Bool) throws
    /// Whether the account's new mail notifies: notifications are on, and neither it nor its
    /// Space is muted, nor is it turned off. Memory only.
    func notifiesAccount(accountId: String) -> Bool
    /// The folder each job uses: the one chosen, and the server's own. The server's is known
    /// once `labels` listed the folders. Gmail has only Archive. Opens the account; disk.
    func roleFolders(accountId: String) throws -> [RoleFolder]
    /// Uses a folder for a job, or (nil) the server's own again. One chosen for another job
    /// leaves it. Gmail takes only Archive (a label archiving also adds). Disk.
    func setRoleFolder(accountId: String, role: FolderRole, labelId: String?) throws
    /// Opens a Microsoft 365 shared mailbox beside the account's own, once the server lets
    /// it. `Invalid` with words when it cannot. Network.
    func addSharedMailbox(accountId: String, address: String) throws
    /// False when it was not there. Disk.
    func removeSharedMailbox(accountId: String, address: String) throws -> Bool

    // MARK: Mailboxes

    /// Disk.
    func mailboxes(accountId: String) throws -> [MailboxEntry]
    /// Disk.
    func cachedThreads(accountId: String, mailbox: Mailbox) throws -> [NimbraCore.ThreadRow]
    /// Network.
    func refreshMailbox(accountId: String, mailbox: Mailbox) throws -> ThreadPage
    /// Several threads' rows, fresh, in the order given; nil for a thread gone from the
    /// account. Network.
    func threadSummaries(accountId: String, threadIds: [String]) throws -> [NimbraCore.ThreadRow?]
    /// One thread's row, fresh. Network.
    func threadSummary(accountId: String, threadId: String) throws -> NimbraCore.ThreadRow
    /// Network.
    func loadMore(accountId: String, mailbox: Mailbox, page: String) throws -> ThreadPage
    /// Whether a run of `mailbox`'s rows (as listed, newest first) has files attached, one
    /// answer per id, nil when not known. Network for Gmail; other accounts answer at once.
    func attachmentFlags(accountId: String, mailbox: Mailbox, threadIds: [String], newestMs: Int64) throws -> [Bool?]
    /// Disk.
    func cachedCounts(accountId: String) throws -> [LabelCount]
    /// Network.
    func counts(accountId: String, labelIds: [String]) throws -> [LabelCount]
    /// Network.
    func search(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage

    // MARK: Mailboxes · one row per message (`AppModel+Messages`)

    /// A page of `mailbox`'s messages, one a row, newest first. Never kept on the device; a
    /// page may be short, or empty with more behind it. Network.
    func messagesPage(accountId: String, mailbox: Mailbox, page: String?, limit: UInt32) throws -> ThreadPage
    /// `search`, one row per message. Network.
    func searchMessages(accountId: String, query: String, page: String?, limit: UInt32) throws -> ThreadPage
    /// Whether a run of a search's rows has files attached, as `attachmentFlags`: the ids
    /// all conversations, or all messages. Network for Gmail.
    func searchAttachmentFacts(accountId: String, query: String, threadIds: [String], newestMs: Int64) throws -> [AttachmentFacts]

    // MARK: Mailboxes · inbox categories (`AppModel+Categories`)

    /// How the account's inbox is divided, and the categories a sender can be put in. Memory only.
    func inboxCategories(accountId: String) throws -> InboxCategories
    /// Changes nothing on the server. Disk.
    func setCategoryStyle(accountId: String, style: CategoryStyle) throws
    /// Which of the inbox's new mail `checkForChanges` names. Disk.
    func setImportantOnly(accountId: String, on: Bool) throws
    /// Gmail only: from then on the engine moves automated mail to its category on Gmail
    /// too. Off, what was moved stays where it is. Disk.
    func setSortOnGmail(accountId: String, on: Bool) throws
    /// The category a sender's mail always goes to; nil: what their mail says. Memory only.
    func senderCategory(accountId: String, address: String) throws -> InboxCategory?
    /// Keeps a sender's category (nil: automatic). On Gmail their conversations are asked
    /// to be moved too, and a refusal is not reported. Network for Gmail.
    func chooseSenderCategory(accountId: String, address: String, category: InboxCategory?) throws

    // MARK: Mailboxes · labels, blocking, All inboxes

    /// Disk.
    func cachedAllInboxes() throws -> [NimbraCore.ThreadRow]
    /// Network.
    func allInboxes(perAccount: UInt32) throws -> AllInboxesPage
    /// Every account's `mailbox` as kept, newest first (not for a label). Disk.
    func cachedEveryMailbox(mailbox: Mailbox) throws -> [NimbraCore.ThreadRow]
    /// The groups of two or more among `rows`, by whom they are with. Memory only.
    func senderGroups(accountId: String?, mailbox: Mailbox, options: GroupOptions, rows: [NimbraCore.ThreadRow]) -> [NimbraCore.SenderGroup]
    /// One page of `mailbox`'s conversations with `address`, not kept on the device.
    /// Network.
    func senderThreads(accountId: String, mailbox: Mailbox, address: String, unreadOnly: Bool, page: String?) throws -> ThreadPage
    /// Every account's `mailbox`, as `allInboxes` lists the inbox (not for a label). Network.
    func everyMailbox(mailbox: Mailbox, perAccount: UInt32) throws -> AllInboxesPage
    /// A domain's brand logo (BIMI), an SVG from the brand's server. Never drawn in a web
    /// view. DNS and network on a miss, else disk. Deprecated in the engine:
    /// `senderPicture` gives the same logo as a bitmap.
    func brandLogo(domain: String) throws -> Data?
    /// Network.
    func labels(accountId: String) throws -> [NimbraCore.Label]
    /// Network (disk when it exists).
    func createLabel(accountId: String, name: String) throws -> NimbraCore.Label
    /// Network.
    func renameLabel(accountId: String, labelId: String, name: String) throws
    /// Network.
    func deleteLabel(accountId: String, labelId: String) throws
    /// Network.
    func relabel(accountId: String, threadId: String, add: [String], remove: [String]) throws
    /// `relabel` for a selection, one outcome for each thread, in order. Network.
    func relabelMany(accountId: String, threadIds: [String], add: [String], remove: [String]) throws -> [ThreadOutcome]
    /// Network.
    func moveToLabel(accountId: String, threadId: String, labelId: String, from: Mailbox) throws
    /// Network.
    func blockSender(accountId: String, address: String, threadId: String?, from: Mailbox) throws
    /// Network (disk without a thread).
    func unblockSender(accountId: String, address: String, threadId: String?) throws
    /// Disk.
    func blockedSenders(accountId: String) throws -> [String]
    /// Network; queued when offline.
    func moveToInbox(accountId: String, threadId: String, from: Mailbox) throws -> ActionOutcome

    // MARK: Gatekeeper

    /// Whether the account holds back mail from people the user does not know. Disk.
    func screenerOn(accountId: String) throws -> Bool
    /// Turns that on, for mail from now on, or off: what waited is in the inbox again. Disk.
    func setScreener(accountId: String, on: Bool) throws
    /// The threads that wait for an answer, newest first, as last looked up: an account's, or
    /// with nil every account's of the Space shown. Disk.
    func screenerWaiting(accountId: String?) throws -> [NimbraCore.ThreadRow]
    /// `screenerWaiting`, once the inboxes were looked through again. Network.
    func checkScreener(accountId: String?) throws -> [NimbraCore.ThreadRow]
    /// Accept: the sender's mail reaches the inbox, what waited and from now on. Disk.
    func letSenderIn(accountId: String, address: String) throws
    /// Block, for a sender who waits; refused, they wait again. Network.
    func blockWaitingSender(accountId: String, address: String) throws
    /// Takes back an answer given in this run: the sender waits again. Network after Block.
    func undoSenderAnswer(accountId: String, address: String) throws

    // MARK: Filters (`AppModel+Filters`)

    /// The account's filters, in the order they run. Disk.
    func filters(accountId: String) throws -> [MailFilter]
    /// Why the account cannot keep `filter`, or nil when it can. Disk.
    func filterProblem(accountId: String, filter: MailFilter) throws -> FilterProblem?
    /// Keeps a filter: a new one without an id goes last. As it is kept, with its id. Disk.
    func saveFilter(accountId: String, filter: MailFilter) throws -> MailFilter
    /// Disk.
    func deleteFilter(accountId: String, filterId: String) throws
    /// Disk.
    func moveFilter(accountId: String, filterId: String, to: UInt32) throws
    /// How many messages the account has now that a search catches, 500 at most. Network.
    func countFilterMatches(accountId: String, query: String) throws -> UInt32
    /// Does what a filter does to the mail it catches now: how many messages. Network.
    func applyFilter(accountId: String, filter: MailFilter) throws -> UInt32
    /// Filters what arrived while Nimbra was closed: how many messages. Network.
    func sweepFilters(accountId: String) throws -> UInt32

    // MARK: Sender pictures

    /// Where senders' pictures come from, in order, each on or off. Memory.
    func avatarSources() -> [AvatarSource]
    /// Disk.
    func setAvatarSources(sources: [AvatarSource]) throws
    /// The sender's picture from the first enabled source that has one; nil for none and
    /// for mail whose authentication failed. Network on a miss, else disk.
    func senderPicture(address: String, authenticity: Authenticity, pixels: UInt32) throws -> SenderPicture?
    /// What `senderPicture` would give from what is kept alone, in order (at most 1000).
    /// Disk, no network.
    func cachedSenderPictures(requests: [SenderPictureRequest]) -> [SenderPicture?]
    /// Forgets every picture kept (Settings › Privacy). Disk.
    func clearAvatarCache() throws
    /// The account's picture for mail from one of the user's own addresses: `ownCopy`
    /// shows it with no check, `received` only on `pass`. Nil for anyone else. Disk.
    func ownPicture(address: String, held: MailHeld) -> OwnPicture?

    /// The colour picked behind the initials of `address` (any case), one of
    /// `colorPalette()`'s; nil for the one its address gives. Memory.
    func avatarColor(address: String) -> String?
    /// Picks that colour, or nil for the address's own. Disk.
    func setAvatarColor(address: String, color: String?) throws

    // MARK: Apple Contacts

    /// Takes every card read from Contacts in place of those handed over before (the first
    /// 50,000 with an address); how many are kept. Disk, never the network.
    func setSystemContacts(contacts: [SystemContact]) throws -> UInt32
    /// Forgets every card and its picture: Apple Contacts is off or access is gone. Disk.
    func clearSystemContacts() throws
    /// How many cards are kept. Disk (and the Keychain the first time).
    func systemContactsCount() throws -> UInt32

    // MARK: People

    /// The people a search field offers for what is typed, best first (at most 50). Disk.
    func searchPeople(query: String, limit: UInt32) -> [FoundPerson]
    /// The search for mail from, to or copied to a person `searchPeople` found (`with:`
    /// and the address), the same on every kind of account; nil when it is not one address.
    /// Memory. (`Engine` answers with the free function.)
    func peopleSearchQuery(address: String) -> String?

    // MARK: Reading

    /// Disk.
    func cachedThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread?
    /// Network.
    func readThread(accountId: String, threadId: String) throws -> NimbraCore.MailThread
    /// One message, by the id of its own row (`isMessageRow`): the thread has it alone.
    /// Never kept on the device. Network.
    func readMessage(accountId: String, rowId: String) throws -> NimbraCore.MailThread
    /// Finds the email a Nimbra link names (`parseMessageLink`), asking each account that
    /// is on until one has it; nil when none does. Only finds, never changes anything. Network.
    func findLinkedMessage(messageId: String) throws -> LinkedMessage?
    /// An attachment's content. Network.
    func downloadAttachment(accountId: String, messageId: String, attachmentId: String) throws -> Data
    /// One of a message's remote images, when the user asked for them: https on a public
    /// host only, size-capped, with a timeout. Network. (`Engine` answers with the free
    /// function `NimbraCore.fetchRemoteImage`.)
    func fetchRemoteImage(url: String) throws -> Data
    /// When an opened thread counts as read: at once (0), after a moment, or only when the
    /// user says so (nil).
    func markReadAfterMs() -> UInt32?
    /// Disk.
    func preferences() -> Preferences

    // MARK: Nickname, colours, storage and backup

    /// What the account is called where accounts are listed; empty shows the address
    /// again. Never sent with mail. Disk.
    func setAccountNickname(accountId: String, nickname: String) throws
    /// One of `colorPalette()`'s (`#rrggbb`), or nil for the app's own. Disk.
    func setAccountColor(accountId: String, color: String?) throws
    /// A label's colour (`#rrggbb` from `colorPalette()`), or nil for none: on Gmail's
    /// server, else on this device. The label after it. Network (Gmail), else disk.
    func setLabelColor(accountId: String, labelId: String, color: String?) throws -> NimbraCore.Label
    /// What each account takes on this device. Disk.
    func storage() -> [AccountStorage]
    /// Clears one account's kept mail; the sign-in and settings stay. Disk.
    func clearAccountMail(accountId: String) throws
    /// The settings backup's bytes (JSON), with no password or token. Memory only.
    func exportSettings() throws -> Data
    /// What importing `bytes` would do, changing nothing; a file that is not a backup is
    /// `Invalid` with words to show. Memory only.
    func reviewSettingsBackup(bytes: Data) throws -> BackupReview
    /// Imports a backup: accounts here take what it has, the ones it has a connection for
    /// are added signed out. Disk.
    func importSettingsBackup(bytes: Data) throws -> BackupReview

    // MARK: Spaces

    /// The Spaces, in the switcher's order; one alone holds every account. Memory only.
    func spaces() -> [NimbraCore.Space]
    /// The id of the Space shown; empty without Spaces. Memory only.
    func activeSpace() -> String
    /// The ids of the accounts listed in the Space shown, in order (every one without
    /// Spaces). Memory only.
    func spaceAccounts() -> [String]
    /// New mail's account in the Space shown; nil with no account in it. Memory only.
    func spaceDefaultAccount() -> String?
    /// Makes a Space at the end with these accounts in it and returns its id; it is not
    /// shown. With none yet, the accounts left out go in a first one named `firstName`; when
    /// none is left out, the new one stands alone. An empty name is `Invalid`. Disk.
    func makeSpace(firstName: String, name: String, icon: String?, color: String?, accountIds: [String]) throws -> String
    /// A Space's name (empty keeps it), icon and colour. Disk.
    func updateSpace(spaceId: String, name: String, icon: String?, color: String?) throws
    /// Deletes a Space, never mail: its accounts go to the first Space left. With the last
    /// one, there are no Spaces. Disk.
    func removeSpace(spaceId: String) throws
    /// Moves a Space to place `to` in the switcher (past the end is last). Disk.
    func moveSpace(spaceId: String, to: UInt32) throws
    /// Puts an account in a Space. Disk.
    func setAccountSpace(accountId: String, spaceId: String) throws
    /// Shows a Space: the Space-scoped lists and calls are its from now on. Disk.
    func switchSpace(spaceId: String) throws
    /// A muted Space's accounts still sync, but notify about nothing and leave the badge. Disk.
    func muteSpace(spaceId: String, muted: Bool) throws
    /// A Space hidden from the badge still notifies; only its unread is not counted. Disk.
    func hideSpaceFromBadge(spaceId: String, hidden: Bool) throws

    // MARK: Actions

    /// Network; queued when offline.
    func apply(accountId: String, threadId: String, action: ThreadAction) throws -> ActionOutcome
    /// `apply` for a selection: one outcome for each thread, in order (done, queued while
    /// offline, or failed with why). A few hundred at most a call. Network.
    func applyMany(accountId: String, threadIds: [String], action: ThreadAction) throws -> [ThreadOutcome]
    /// Deletes what a thread has in Trash (else in Spam) for good, from the server too; its
    /// messages elsewhere stay (Gmail may need `NeedsFullAccess` first: Google's full mail
    /// access). Network.
    func deleteThread(accountId: String, threadId: String) throws
    /// Empty Trash or Empty Spam: everything in the account's `bin` deleted for good, every
    /// page of it; how many it deleted (0: it was empty). Gmail may need `NeedsFullAccess`
    /// first. List the bin again after, a failure too. Network, long for a big folder.
    func emptyBin(accountId: String, bin: MessageBin) throws -> UInt32
    /// Network (disk when it is already out).
    func snooze(accountId: String, threadId: String, untilMs: Int64, onlyIfNoReply: Bool) throws
    /// Disk.
    func snoozed(accountId: String) throws -> [SnoozedThread]

    // MARK: Compose

    /// The account's signatures, its default marked. Disk.
    func signatures(accountId: String) -> [SignatureInfo]
    /// What a reply, reply-all or forward starts with. Disk, else network.
    func startAnswer(accountId: String, threadId: String, kind: AnswerKind, dateText: String) throws -> DraftStart
    /// Where the draft now is: its id (the same across saves) and its thread, which Gmail
    /// changes at every save of a draft that is not a reply. Network.
    func saveDraft(accountId: String, draftId: String?, message: OutgoingMessage) throws -> SavedDraft
    /// Network.
    func deleteDraft(accountId: String, draftId: String) throws
    /// The draft in a Drafts thread. Network.
    func draftForThread(accountId: String, threadId: String) throws -> DraftMessage
    /// A draft by its id, which a save keeps (`NotFound` when Drafts no longer has it). Network.
    func draft(accountId: String, draftId: String) throws -> DraftMessage
    /// Whether a draft being edited is still saved, was deleted or was sent elsewhere
    /// (Gmail alone tells a sent one apart), since its last save at `savedAtMs`. An error
    /// tells nothing: ask again later. Network.
    func draftState(accountId: String, draftId: String, threadId: String?, savedAtMs: Int64) throws -> DraftState
    /// Address suggestions, best first. Disk.
    func suggestContacts(accountId: String, query: String, present: [String]) throws -> [NimbraCore.Person]
    /// Learns a little more about who the account writes with, for the suggestions (one
    /// page of Sent or of the mail that came in). Whether there is more to learn. Network.
    func learnContacts(accountId: String) throws -> Bool
    /// How long to wait before each `learnContacts` step, so it never competes with the
    /// mail being read. (`Engine` answers with the free function.)
    func contactScanPauseSeconds() -> UInt32

    // MARK: Templates

    /// The mail templates, in the order they were made: every account's. Memory only.
    func templates() -> [MailTemplate]
    /// The template of that name (case and spaces aside), which `saveTemplate` would replace.
    /// Memory only.
    func templateNamed(name: String) -> MailTemplate?
    /// Saves a message as a template: `html` is what was written, without the signature and the
    /// quote. One of that name is replaced, in its place; without a name it is `untitled`. As it
    /// was kept. This and the next three throw `TemplateError`. Disk.
    func saveTemplate(name: String, untitled: String, subject: String, html: String) throws -> MailTemplate
    /// An empty name changes nothing. Disk.
    func renameTemplate(templateId: String, name: String) throws
    /// The template as it was, for `restoreTemplate`; nil when there is no such one. Disk.
    func deleteTemplate(templateId: String) throws -> DeletedTemplate?
    /// Puts a deleted template back in its place, unless its name was taken since or there is
    /// no room for it. Disk.
    func restoreTemplate(deleted: DeletedTemplate) throws

    // MARK: Sending

    /// Checks and keeps the message, held for the undo time. Disk and Keychain.
    func queueSend(accountId: String, message: OutgoingMessage, draftId: String?) throws -> OutgoingSend
    /// What an earlier run left unsent. Network.
    func unsent(accountId: String) throws -> UnsentReport
    /// A send `deliver` left waiting: `catchUp` sends it.
    func waitForConnection(send: OutgoingSend)
    /// Network.
    func catchUp(accountId: String) throws -> CatchUpResult
    /// What waits, and when to look again. Disk.
    func pendingWork(accountId: String) throws -> PendingWork
    /// Network.
    func scheduleSend(accountId: String, message: OutgoingMessage, draftId: String?, atMs: Int64) throws -> ScheduledSend
    /// Disk.
    func scheduledSends(accountId: String) throws -> [ScheduledSend]
    /// Disk.
    func cancelScheduled(accountId: String, draftId: String) throws
    /// Sends the Send later messages that are due, and says what became of each that left
    /// the list: sent (and its copy in Sent), gone, or `unknown` when the server's answer
    /// never came: that one is never sent again by itself and its draft stays in Drafts.
    /// Network.
    func sendDueWithReport(accountId: String) throws -> [ScheduledReport]
    /// Files in Sent the copies an IMAP account kept of messages it sent, never sending one
    /// again; nil when none was kept (every other provider files its own). Network.
    func fileSentCopies(accountId: String) throws -> SentCopy?

    // MARK: Notifications

    /// Cancels a snooze (Undo): the thread back in the inbox. Network.
    func unsnooze(accountId: String, threadId: String) throws
    /// Brings back the snoozes due by now; the ones that came back. Network.
    func wakeDue(accountId: String) throws -> [SnoozedThread]
    /// What changed since `cursor`, and what to notify about. Network.
    func checkForChanges(accountId: String, cursor: String?) throws -> SyncResult
    /// The app icon's number (0 when the badge is off). Disk.
    func badgeCount() throws -> UInt32
    /// The account's unread conversations in the user's own folders and labels, outside
    /// the inbox, kept for `badgeCount` while Preferences count all folders. Network, then
    /// disk.
    func countUnreadElsewhere(accountId: String) throws -> UInt32

    // MARK: Push

    /// Tells Nimbra's push server this device's APNs token, its environment and how Gmail
    /// changes arrive. Only when one of them changed, or about once a day. Network.
    func registerPushDevice(server: PushServer, apnsToken: String, environment: PushEnvironment, gmailMode: GmailPushMode) throws
    /// Pushes the account's new inbox mail to this device; `existing`, the registration
    /// kept for it, is ended first. Network.
    func enablePush(accountId: String, target: PushTarget, existing: PushRegistration?) throws -> PushRegistration
    /// Renews it before it ends, or when a renew push comes in. Network.
    func renewPush(accountId: String, target: PushTarget, registration: PushRegistration) throws -> PushRegistration
    /// Stops pushing the account to this device (before removing it; its notifications
    /// turned off). Network.
    func disablePush(accountId: String, server: PushServer, registration: PushRegistration) throws

    // MARK: Settings

    /// Disk.
    func setPreferences(preferences: Preferences) throws
    /// Clears the mail every account keeps on this device, with the blocked senders and the
    /// learnt addresses. The server's mail, the sign-ins and the settings stay, and so do the
    /// snoozes, the reminders, Send later and what waits for the connection. Disk.
    func clearKeptMail()
    /// A new, empty signature for the account. Its id. Disk.
    func addSignature(accountId: String) throws -> String
    /// Its HTML is cleaned before it is kept. Disk.
    func updateSignature(signatureId: String, name: String, html: String) throws
    /// Disk.
    func deleteSignature(signatureId: String) throws
    /// `nil`: no signature by default. Disk.
    func setDefaultSignature(accountId: String, signatureId: String?) throws
    /// The signature a message from `from` starts with: the alias's own when one was
    /// chosen, else the account's default. `from`: an alias's address, or nil (or the
    /// account's own) for the account's. Memory only.
    func signatureFor(accountId: String, from: String?) -> SignatureInfo?
    /// What was chosen for the alias: its account's default, or its own signature or none.
    /// Memory only.
    func aliasSignature(accountId: String, address: String) -> AliasSignatureChoice
    /// Mail from the alias starts with its account's default (`followAccount`), else with
    /// `signatureId` (nil: none). Disk.
    func setAliasSignature(accountId: String, address: String, followAccount: Bool, signatureId: String?) throws
    /// Makes Gmail's signature for `address` one of the account's: the alias's own, or the
    /// account's default for its own address. Its id. Disk.
    func importGmailSignature(accountId: String, address: String) throws -> String

    // MARK: Signing and encrypting (OpenPGP and S/MIME)

    /// What the account signs and encrypts with, and what its new messages ask for. An error
    /// (the Keychain refused) is never "no key". Keychain and disk.
    func accountSecurity(accountId: String) throws -> AccountSecurity
    /// Disk.
    func setDefaultProtection(accountId: String, sign: Bool, encrypt: Bool) throws
    /// The standard new mail uses, for an account with both. Disk.
    func chooseSecurityScheme(accountId: String, scheme: SecurityScheme) throws
    /// Why a message cannot be signed or encrypted as it asks; nil when it can. Keychain, disk.
    func protectionProblem(accountId: String, message: OutgoingMessage) throws -> ProtectionProblem?
    /// The account's own key: its facts, never the key. Keychain.
    func openpgpKey(accountId: String) throws -> OpenPgpKey?
    /// Makes the account a key, in place of any it had. Keychain.
    func generateOpenpgpKey(accountId: String) throws -> OpenPgpKey
    /// Imports a secret key; `KeyImport(needsPassphrase)` when it is locked and none is given.
    /// Keychain.
    func importOpenpgpKey(accountId: String, bytes: Data, passphrase: String?) throws -> OpenPgpKey
    /// The public key, armored; nil without one. Keychain.
    func exportOpenpgpPublicKey(accountId: String) throws -> String?
    /// The secret key, armored and locked with `passphrase` (nil: open). Keychain.
    func exportOpenpgpBackup(accountId: String, passphrase: String?) throws -> String?
    /// Keychain.
    func removeOpenpgpKey(accountId: String) throws
    /// Asks the Keychain for the key again on next use. Memory only.
    func refreshOpenpgpKey(accountId: String)
    /// The public key as a file to attach; nil without one. Keychain.
    func openpgpPublicKeyFile(accountId: String) throws -> OutgoingFile?
    /// People's keys, and the accounts' own. Disk.
    func openpgpBook() -> [KnownOpenPgpKey]
    /// Disk.
    func openpgpKnownKey(fingerprint: String) -> KnownOpenPgpKey?
    /// The key a changed one took the place of. Disk.
    func openpgpKeyBefore(fingerprint: String) -> KnownOpenPgpKey?
    /// Disk.
    func importOpenpgpPublicKeys(bytes: Data) throws -> [OpenPgpKey]
    /// Adds the key a message carries as a file, not verified. Network.
    func addAttachedOpenpgpKey(accountId: String, messageId: String, attachmentId: String) throws -> [OpenPgpKey]
    /// The person compared the fingerprint, or accepts a changed key. Disk.
    func verifyOpenpgpKey(fingerprint: String) throws
    /// Disk.
    func removeOpenpgpBookKey(fingerprint: String) throws
    /// Which of `addresses` have no key to encrypt with. Disk.
    func missingOpenpgpKeys(addresses: [String]) -> [String]
    /// The key an address's own domain publishes, into the book. Network.
    func discoverOpenpgpKey(accountId: String, address: String) throws -> OpenPgpKey?
    /// The key keys.openpgp.org has, into the book: the server learns the address asked
    /// for, so only when the person asks for it. Network.
    func searchOpenpgpKeyserver(address: String) throws -> OpenPgpKey?
    /// The account's certificate: its facts. Keychain.
    func smimeCertificate(accountId: String) throws -> SecurityCertificate?
    /// Imports a `.p12` with its private key. Keychain.
    func importSmimeCertificate(accountId: String, p12: Data, password: String) throws -> SecurityCertificate
    /// Keychain.
    func removeSmimeCertificate(accountId: String) throws

    // MARK: Pictures in signatures

    /// Prepares and keeps a picture for signatures (PNG, JPEG, GIF or WebP, up to 10 MB);
    /// one it does not take is `Invalid`. Disk.
    func addSignaturePicture(bytes: Data) throws -> KeptSignaturePicture
    /// The kept picture a signature's `<img src>` points to, as a `data:` address; nil when
    /// it is not one, or no longer kept. Disk.
    func signaturePictureDataUri(src: String) -> String?
    /// A signature's HTML to show, its pictures in it: never saved. Disk.
    func signatureHtmlShown(html: String) -> String

    // MARK: Calendars (`EngineHost.calendar`: they throw a `CalendarError`)

    /// The accounts whose calendars are connected, apart from the mail's. Disk.
    func calendarAccounts() throws -> [CalendarAccount]
    /// Memory only.
    func beginCalendarSignIn(service: CalendarService, redirectUri: String, hint: String?) throws -> SignInRequest
    /// Network.
    func finishCalendarSignIn(requestId: String, callbackUrl: String) throws -> CalendarAccount
    /// Memory only.
    func cancelCalendarSignIn(requestId: String)
    /// iCloud, Fastmail, Nextcloud, with a password. `server` is empty to find it. Network.
    func addCaldavCalendar(user: String, password: String, server: String) throws -> CalendarAccount
    /// Forgets the account here; nothing changes at its provider. Disk and Keychain.
    func removeCalendarAccount(accountId: String) throws
    /// Disk.
    func setCalendarShown(accountId: String, calendarId: String, shown: Bool) throws
    /// What was kept of every account the last time, for whole months. Disk.
    func keptEvents(from: CalendarDay, to: CalendarDay) throws -> [CalendarAgenda]
    /// Network.
    func refreshEvents(accountId: String, from: CalendarDay, to: CalendarDay) throws -> CalendarAgenda
    /// Its guests are invited. Network.
    func createEvent(accountId: String, calendarId: String, draft: EventDraft) throws -> CalendarEvent
    /// Its guests are told. Network.
    func updateEvent(event: CalendarEvent, draft: EventDraft, times: EventTimes) throws -> CalendarEvent
    /// Its guests are told. Network.
    func deleteEvent(event: CalendarEvent, times: EventTimes) throws
    /// Its organizer is told. Network.
    func answerEvent(event: CalendarEvent, answer: EventAnswer, times: EventTimes) throws
    /// Which times of a repeating event can be deleted. Disk.
    func eventDeleteTimes(event: CalendarEvent) throws -> [EventTimes]
    /// Which times of a repeating event can be changed so. Disk.
    func eventUpdateTimes(event: CalendarEvent, draft: EventDraft) throws -> [EventTimes]
}

nonisolated extension Engine: MailEngine {
    /// `watch` under a name that returns the protocol, so fakes can answer it.
    func changeWatch(accountId: String) throws -> any ChangeWatchProtocol {
        try watch(accountId: accountId)
    }

    // MARK: Reading

    /// The engine's free function, as a method fakes can answer.
    func fetchRemoteImage(url: String) throws -> Data {
        try NimbraCore.fetchRemoteImage(url: url)
    }

    // MARK: Compose

    /// The engine's free function, as a method fakes can answer.
    func contactScanPauseSeconds() -> UInt32 {
        NimbraCore.contactScanPauseSeconds()
    }

    // MARK: Pictures in signatures

    /// The engine's free function, as a method fakes can answer.
    func addSignaturePicture(bytes: Data) throws -> KeptSignaturePicture {
        try NimbraCore.addSignaturePicture(bytes: bytes)
    }

    /// The engine's free function, as a method fakes can answer.
    func signaturePictureDataUri(src: String) -> String? {
        NimbraCore.signaturePictureDataUri(src: src)
    }

    /// The engine's free function, as a method fakes can answer.
    func signatureHtmlShown(html: String) -> String {
        NimbraCore.signatureHtmlShown(html: html)
    }

    // MARK: People

    /// The engine's free function, as a method fakes can answer.
    func peopleSearchQuery(address: String) -> String? {
        NimbraCore.peopleSearchQuery(address: address)
    }
}
