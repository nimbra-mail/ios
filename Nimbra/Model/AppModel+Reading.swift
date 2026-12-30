import Foundation
import NimbraCore

/// Reading: a thread's messages, from the device when it keeps them, else from the
/// server; when it counts as read; its files and remote images. Search is
/// `AppModel+Search`. The Thread screen builds on these.
extension AppModel {
    /// Whether Reply all reaches anyone Reply does not, from the thread's latest message
    /// and the account answering it (`Message.canReplyAll`). Nil while its messages are
    /// not read yet: Reply all is offered then, as before.
    func replyAllReachesOthers(_ id: MailThread.ID) -> Bool? {
        guard let latest = thread(id)?.latest, let account = account(id.account) else { return nil }
        return latest.canReplyAll(ownAddresses: account.addresses)
    }

    /// Who Reply and Reply all go to from the open thread, when they differ: what its Reply
    /// button asks. Nil when Reply all adds nobody, or its messages are not read yet.
    func replyChoices(_ id: MailThread.ID) -> ReplyChoices? {
        guard replyAllReachesOthers(id) == true, let latest = thread(id)?.latest, let account = account(id.account) else { return nil }
        let reach = latest.answerReach(ownAddresses: account.addresses)
        let people = [latest.replyTo, latest.from].compactMap(\.self) + latest.to
        // Its name only when there is one person to name.
        let person = reach.reply.count == 1 ? people.first { reach.reply.contains($0.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()) } : nil
        return ReplyChoices(name: person?.firstName, count: reach.all.count)
    }

    /// Opens a thread: Preferences again, its messages, and marking it read when
    /// `markReadAfter` says (cancelled with the task, when the thread is left before then).
    func open(_ id: MailThread.ID) async {
        keptUnread.remove(id)
        await loadReadingOptions()
        async let messages: Void = loadThenPrepareNeighbours(id)
        await markReadWhenDue(id)
        await messages
    }

    /// The thread's messages, then its neighbours' in the background.
    private func loadThenPrepareNeighbours(_ id: MailThread.ID) async {
        await loadMessages(id)
        prepareNeighbours(of: id)
    }

    // MARK: Neighbours

    /// The threads just above and below `id` in the list it was opened from: the last
    /// mailbox shown when it lists the thread, else the inbox, another listing, the
    /// search's results or the snoozed ones.
    func neighbours(of id: MailThread.ID) -> [MailThread.ID] {
        let lists = [lastShown.flatMap { listings[$0]?.threads }, inboxListing?.threads]
            + listings.values.map { Optional($0.threads) }
            + [searchResults, snoozedThreads[id.account]]
        guard let list = lists.lazy.compactMap(\.self).first(where: { $0.contains { $0.id == id } }),
              let index = list.firstIndex(where: { $0.id == id }) else { return [] }
        return [index + 1, index - 1].filter(list.indices.contains).map { list[$0].id }
    }

    /// Reads the neighbours of an opened thread ahead, as the Mac fetches the threads on
    /// screen: each one the device does not keep yet is read from the server and kept,
    /// so opening it next is instant, also offline. They are not marked read, and nothing
    /// shown changes. One at a time, one thread's worth; opening another thread cancels
    /// what is left.
    func prepareNeighbours(of id: MailThread.ID) {
        preparing?.cancel()
        preparing = keepAhead(neighbours(of: id))
    }

    /// Reads ahead the newest threads of the inbox shown, after a refresh: what came in is
    /// kept on the device before it is opened, so opening it does not wait on the network
    /// (or fail while iOS is still waking it). A refresh starts it over.
    func readInboxAhead() {
        readingAhead?.cancel()
        let newest = (inboxListing?.threads ?? []).prefix(Self.inboxReadAhead).map(\.id)
        readingAhead = keepAhead(newest)
    }

    /// How many of the inbox's newest threads are read ahead.
    static let inboxReadAhead = 10

    /// Reads each thread the device does not keep yet from the server and keeps it, one
    /// at a time. Not marked read, and nothing shown changes. A message listed on its own has
    /// nowhere to be kept, and is left out. Nil when there is nothing.
    private func keepAhead(_ ids: [MailThread.ID]) -> Task<Void, Never>? {
        let ahead = ids.filter { !$0.isMessage && opened[$0]?.messages.isEmpty ?? true }
        guard !ahead.isEmpty, let host else { return nil }
        return Task {
            for id in ahead {
                guard !Task.isCancelled else { return }
                // Quietly: a failure (offline, gone) is for when it is opened.
                _ = try? await host.call { engine in
                    if try engine.cachedThread(accountId: id.account, threadId: id.thread) == nil {
                        _ = try engine.readThread(accountId: id.account, threadId: id.thread)
                    }
                }
            }
        }
    }

    /// Preferences as reading follows them. Disk.
    func loadReadingOptions() async {
        let read = await engine { ReadingOptions($0.preferences(), markReadAfterMs: $0.markReadAfterMs()) }
        if let read { readingOptions = read }
    }

    /// Marks an opened thread read at once, after the delay, or never, as Preferences say;
    /// not when it was left (cancelled) or marked unread meanwhile.
    func markReadWhenDue(_ id: MailThread.ID) async {
        guard let after = readingOptions.markReadAfter else { return }
        if after > .zero {
            do { try await readingSleep(after) } catch { return }
        }
        guard !Task.isCancelled, !keptUnread.contains(id) else { return }
        await markRead(id)
    }

    /// Mark as unread from the open thread: it stays unread while it is open.
    func keepUnread(_ id: MailThread.ID) async {
        keptUnread.insert(id)
        await markUnread(id)
    }

    /// Reads a thread's messages into `opened`: what the device keeps at once, else from
    /// the server. Network when they are not kept. Offline, the network is woken and it
    /// is read once more before saying so (the radio rests until iOS's own networking
    /// wakes it: at launch, back in front). A failure is shown in the thread
    /// (`unreadable`), not in an alert, and is read again once the connection is back
    /// (`retryUnreadable`).
    func loadMessages(_ id: MailThread.ID) async {
        guard let summary = thread(id), host != nil else { return }
        unreadable.remove(id)
        unreadableReasons[id] = nil
        // An open group's older one stays, also once the group is closed and forgotten.
        if opened[id] == nil, !foundCopies(of: id).isEmpty { opened[id] = summary }
        // One already read stays as it is: a message's own is not kept, so offline it is
        // still here.
        if id.isMessage, opened[id]?.messages.isEmpty == false { return }
        let work: @Sendable (any MailEngine) throws -> NimbraCore.MailThread = { try $0.thread(of: id) }
        var reason: String?
        let read = await engineWakingNetwork(
            for: id.account, within: Self.readNetworkWait,
            failed: { error in reason = error == .offline ? nil : error.message },
            work: work
        )
        if read == nil {
            guard !Task.isCancelled else { return }
        }
        guard let read, !read.messages.isEmpty else {
            if opened[id]?.messages.isEmpty ?? true {
                unreadable.insert(id)
                unreadableReasons[id] = reason
            }
            return
        }
        var thread = opened[id] ?? summary
        thread.arrange(read.messages.map(Message.init), in: bin(openedIn: id))
        thread.messageCount = thread.messages.count
        if let latest = thread.messages.last {
            thread.sender = latest.from
            thread.isDraft = latest.isDraft
        }
        thread.subject = MailThread.protectedSubject(thread.messages, listed: thread.subject)
        opened[id] = thread
    }

    /// The longest an opened thread waits for the network to come back before it says
    /// it could not be loaded.
    static let readNetworkWait: Duration = .seconds(10)

    /// Reads again the threads that could not be loaded: the connection is back.
    func retryUnreadable() async {
        for id in unreadable {
            await loadMessages(id)
        }
    }

    // MARK: Showing a message

    /// Whether a message shows its HTML in the web view (else the reader).
    func showsOriginal(_ message: Message) -> Bool {
        // One that could not be decrypted has nothing of its own to show.
        guard message.html != nil, !message.isLocked else { return false }
        return readingOptions.originalView != otherView.contains(message.id)
    }

    /// Switches one message between its original formatting and the reader.
    func switchView(_ message: Message) {
        if otherView.contains(message.id) { otherView.remove(message.id) } else { otherView.insert(message.id) }
    }

    /// Whether a message's remote images load: the original view follows Preferences (Load
    /// remote images, or a sender whose images always load and whose message passed DMARC:
    /// the engine's `imagesLoad`), the reader asks every time, as on the Mac. The user's own
    /// copies follow the plain setting. "Load images" allows them for the session: the only
    /// way in Spam and Trash (`isBinned`), and in a conversation with a message S/MIME
    /// decrypted (`Message.isChangeable`) unless its sender is listed and passed DMARC.
    func loadsImages(_ message: Message, in thread: MailThread.ID) -> Bool {
        if imagesAllowed.contains(message.id) { return true }
        guard showsOriginal(message), !isBinned(message, in: thread) else { return false }
        let loadImages = readingOptions.loadImages && !conversation(of: message, in: thread).contains(where: \.isChangeable)
        if message.ownCopy { return loadImages }
        if message.isChangeable, message.authenticity != .pass { return false }
        var rule = preferences
        rule.loadImages = loadImages
        rule.imagesFrom = readingOptions.imagesFrom
        return imagesLoad(preferences: rule, address: message.from.email, authenticity: message.authenticity)
    }

    /// Whether a message is in Spam or Trash, or its conversation in Spam, wherever it is
    /// open (a search finds it too): an image loading there tells a spammer that someone reads
    /// the address. Trash counts because spam is deleted into it. A conversation with only
    /// some message deleted is not, but that message is.
    func isBinned(_ message: Message, in thread: MailThread.ID) -> Bool {
        message.bin != nil || conversation(of: message, in: thread).contains { $0.bin == .spam } || isListedOnlyInBins(thread)
    }

    /// A message with the others of its conversation, those set aside too.
    private func conversation(of message: Message, in thread: MailThread.ID) -> [Message] {
        [message] + (opened[thread].map { $0.messages + $0.aside } ?? [])
    }

    /// Whether every list a thread is in is a Trash or a Spam: for messages that do not say
    /// where they are (kept before they did, or a shared mailbox's, whose folders are its own).
    private func isListedOnlyInBins(_ id: MailThread.ID) -> Bool {
        let keys = shownIn(id)
        return !keys.isEmpty && keys.allSatisfy { key in
            if case .label(let label) = key.mailbox {
                let role = sharedFolder(label, in: id.account)?.role
                return role == .trash || role == .spam
            }
            return Self.bin(of: key.mailbox) != nil
        }
    }

    // MARK: Images in the reader

    /// Whether the reader shows a conversation's images: as its strip last chose, else as
    /// Settings says (`readerImages`), as on the Mac.
    func readerImagesShown(_ thread: MailThread.ID) -> Bool {
        readingOptions.readerImages != readerImagesFlipped.contains(thread)
    }

    /// Show images, or Hide images, for one conversation in the reader; back to Settings'
    /// way, nothing is kept.
    func flipReaderImages(_ thread: MailThread.ID) {
        if readerImagesFlipped.contains(thread) { readerImagesFlipped.remove(thread) } else { readerImagesFlipped.insert(thread) }
    }

    /// Whether a message in the reader loads its remote images: as `loadsImages` says, and
    /// also once its conversation's images were asked for with Settings' off (asking for
    /// them is asking for them to load). Never while they are left out.
    func readerLoadsImages(_ message: Message, in thread: MailThread.ID) -> Bool {
        guard readerImagesShown(thread) else { return false }
        return loadsImages(message, in: thread) || !readingOptions.readerImages
    }

    /// What "Always from" adds to the senders whose images always load for this message:
    /// its address, and its domain. Empty unless the message passed DMARC (a forged sender
    /// is never trusted), is someone else's, is not in Spam or Trash (where the list
    /// loads nothing), and its sender is not listed already.
    func alwaysLoadChoices(_ message: Message, in thread: MailThread.ID) -> [ImagesSource] {
        guard message.authenticity == .pass, !message.ownCopy, !isBinned(message, in: thread),
              !imagesListed(imagesFrom: readingOptions.imagesFrom, address: message.from.email) else { return [] }
        return [false, true].compactMap { wholeDomain in
            imagesEntry(address: message.from.email, wholeDomain: wholeDomain).map { ImagesSource(entry: $0, wholeDomain: wholeDomain) }
        }
    }

    /// Always loads remote images from the message's sender or their domain: added to
    /// Preferences (read again first, so nothing else changes), and the message's load at once.
    func alwaysLoadImages(_ source: ImagesSource, for message: Message, in thread: MailThread.ID) async {
        guard alwaysLoadChoices(message, in: thread).contains(source) else { return }
        imagesAllowed.insert(message.id)
        guard await loadPreferences(), !preferences.imagesFrom.contains(source.entry) else { return }
        await setPreference(\.imagesFrom, preferences.imagesFrom + [source.entry])
        readingOptions.imagesFrom = preferences.imagesFrom
    }

    /// Stops always loading remote images from these senders and domains (Settings).
    func removeImagesFrom(_ entries: [String]) async {
        guard await loadPreferences() else { return }
        await setPreference(\.imagesFrom, preferences.imagesFrom.filter { !entries.contains($0) })
        readingOptions.imagesFrom = preferences.imagesFrom
    }

    /// One remote image, through the engine (https on a public host only), kept for the
    /// session. Network. Nil when it cannot be had.
    func remoteImage(_ url: String) async -> Data? {
        if let kept = remoteImages[url] { return kept }
        guard let data = await engine(work: { try $0.fetchRemoteImage(url: url) }) else { return nil }
        // A session's worth: an inbox of newsletters, not every image ever shown.
        if remoteImages.count >= 200 { remoteImages.removeAll() }
        remoteImages[url] = data
        return data
    }

    // MARK: Files

    /// Downloads an attachment, into memory alone. Network. Nil when it failed (said in an
    /// alert).
    func attachmentData(_ attachment: Attachment, in thread: MailThread.ID) async -> Data? {
        let data = await engine(for: thread.account, report: true) {
            try $0.downloadAttachment(accountId: thread.account, messageId: attachment.messageID, attachmentId: attachment.attachmentID)
        }
        if data != nil { reached(thread.account) }
        return data
    }

    /// Downloads an attachment into a protected file of its own for Quick Look, which takes
    /// nothing else, and for sharing one that came in the clear (`AttachmentFiles`). Network.
    /// Nil when it failed (said in an alert).
    func attachmentFile(_ attachment: Attachment, in thread: MailThread.ID) async -> URL? {
        guard let data = await attachmentData(attachment, in: thread) else { return nil }
        return attachmentFile(data, of: attachment, in: thread)
    }

    /// Writes a downloaded attachment into its protected file.
    func attachmentFile(_ data: Data, of attachment: Attachment, in thread: MailThread.ID) -> URL? {
        do {
            return try AttachmentFiles.write(data, named: attachment.name, for: thread)
        } catch {
            alert = .failed(String(localized: "The attachment could not be opened."))
            return nil
        }
    }

    // MARK: Actions from the thread

    /// Done from the open thread: archived, with Undo.
    @discardableResult
    func markDoneFromThread(_ id: MailThread.ID) async -> Removal? {
        await removeUndoably(id, .done, message: String(localized: "Marked done"))
    }

    /// Moves a thread to Trash, with Undo; it leaves the open mailbox.
    @discardableResult
    func trash(_ id: MailThread.ID) async -> Removal? {
        await removeUndoably(id, .trash, message: String(localized: "Moved to trash"))
    }

    /// Reports a thread as spam, with Undo (Not spam); it leaves the open mailbox. Network.
    @discardableResult
    func reportSpam(_ id: MailThread.ID) async -> Removal? {
        await removeUndoably(id, .spam, message: String(localized: "Reported as spam"))
    }

    /// Whether a thread can be reported as spam where it is: not from Spam or Trash.
    func canReportSpam(_ id: MailThread.ID) -> Bool {
        let place = outsideInbox(id)
        return place != .spam && place != .trash
    }

    /// Whether the thread is listed in an inbox (its account's, a split category, or every
    /// account's).
    func isListedInInbox(_ id: MailThread.ID) -> Bool {
        shownIn(id).contains { $0.mailbox.isInboxLike }
    }

    /// Which messages a thread shows where it is open: in Trash only those in Trash, in Spam
    /// only those in Spam, anywhere else neither (`MailThread.arrange`).
    func bin(openedIn id: MailThread.ID) -> MessageBin? {
        switch outsideInbox(id) {
        case .trash: .trash
        case .spam: .spam
        default: nil
        }
    }

    /// The mailbox a thread is listed in, other than an inbox, Starred or a split
    /// category: where Move to Inbox applies. Nil when it is in an inbox.
    func outsideInbox(_ id: MailThread.ID) -> Mailbox? {
        let keys = shownIn(id).map(\.mailbox)
        guard !keys.contains(where: \.isInboxLike) else { return nil }
        return keys.first { $0 != .starred && $0 != .important }
    }

    /// Back into the inbox with the engine's own move, as the Mac does: restored from Trash,
    /// not spam from Spam, else out of the archive. The thread leaves only the list it was
    /// moved out of (Trash, Spam or Done); an inbox, Starred or a label keeps it. Undo puts
    /// it back there.
    @discardableResult
    func moveToInbox(_ id: MailThread.ID) async -> Removal? {
        let from = outsideInbox(id) ?? source(of: id)
        let action: ThreadAction = switch from {
        case .trash: .untrash
        case .spam: .notSpam
        default: .moveToInbox
        }
        let leaves: Mailbox? = [.trash, .spam, .done].contains(from) ? from : nil
        let places = listings.compactMap { key, listing -> (key: ListingKey, index: Int, thread: MailThread)? in
            guard key.account == id.account, key.mailbox == leaves,
                  let index = listing.threads.firstIndex(where: { $0.id == id }) else { return nil }
            return (key: key, index: index, thread: listing.threads[index])
        }
        let before = listings
        let copies = foundCopies(of: id).filter { $0.key.key.mailbox == leaves }
        // Back in the inbox: no longer kept out of it, only out of where it now left.
        forgetLeft(id)
        for place in places { listings[place.key]?.threads.removeAll { $0.id == id } }
        _ = leaveFound([id]) { $0.mailbox == leaves }
        noteLeft(id, from: places.map(\.key) + copies.keys.map(\.key))
        let outcome = await engine(for: id.account, report: true) {
            try $0.moveToInbox(accountId: id.account, threadId: id.thread, from: from)
        }
        switch outcome {
        case nil:
            listings = before
            giveBack(copies)
            forgetLeft(id)
            return nil
        case .done: reached(id.account)
        // Offline: it waits on the device and is made once the server can be reached.
        case .queued: isOffline = true
        }
        if outcome == .done { await loadCachedCounts(id.account) }
        guard let inverse = undoAction(action: action) else { return nil }
        let removal = Removal(id: id, inverse: inverse, places: places, found: copies, wentOut: outcome == .done)
        let message = from == .trash ? String(localized: "Restored") : String(localized: "Moved to inbox")
        show(Toast(icon: .done, text: message)) { [weak self] in await self?.undo(removal) }
        return removal
    }

    /// A thread taken out of the listings by an action, and how to put it back.
    struct Removal {
        let id: MailThread.ID
        /// The engine's inverse (`undoAction`): Undo after Done is Move to Inbox.
        let inverse: ThreadAction
        /// Where it was listed, to show it there again at once.
        let places: [(key: ListingKey, index: Int, thread: MailThread)]
        /// The groups whose search had it.
        let found: [SenderGroupRef: MailThread]
        /// The server took it, so the counts follow it; one that waits offline left them
        /// as they were.
        let wentOut: Bool

        /// Whether it took an unread thread off the inbox's count.
        var loweredInboxCount: Bool {
            wentOut && places.contains { $0.key.mailbox.isInboxLike && $0.thread.isUnread }
        }
    }

    /// Applies an action that takes the thread out, then offers Undo in a toast, as the
    /// Mac does. Nil when the engine refused it or it has no inverse.
    private func removeUndoably(_ id: MailThread.ID, _ action: ThreadAction, message: String) async -> Removal? {
        let places = listings.compactMap { key, listing in
            listing.threads.firstIndex { $0.id == id }.map { (key: key, index: $0, thread: listing.threads[$0]) }
        }
        let found = foundCopies(of: id)
        guard let outcome = await act(id, action, removes: true), let inverse = undoAction(action: action) else { return nil }
        let removal = Removal(id: id, inverse: inverse, places: places, found: found, wentOut: outcome == .done)
        show(Toast(icon: .done, text: message)) { [weak self] in await self?.undo(removal) }
        return removal
    }

    /// Undo: the thread is listed where it was at once, and the engine makes the inverse
    /// (queued while offline). Refused, it is taken out again.
    func undo(_ removal: Removal) async {
        forgetLeft(removal.id)
        for place in removal.places where listings[place.key]?.threads.contains(where: { $0.id == removal.id }) == false {
            let threads = listings[place.key]?.threads ?? []
            listings[place.key]?.threads.insert(place.thread, at: min(place.index, threads.count))
        }
        giveBack(removal.found)
        let account = removal.id.account
        switch await act(removal.id, removal.inverse) {
        case nil: remove(removal.id)
        case .done:
            await loadCachedCounts(account)
            await updateBadge()
        // Offline, the engine counts again only once it is made: until then, counted here.
        case .queued:
            if removal.loweredInboxCount { unread[account]?["INBOX", default: 0] += 1 }
        }
        // It may have waited in Gatekeeper, not been listed.
        if removal.places.isEmpty { await checkWaitingMail() }
    }
}
