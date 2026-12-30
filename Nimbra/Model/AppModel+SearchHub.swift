import Foundation
import NimbraCore

/// What Search shows before anything is typed (`SearchHub`), from the lists and the threads
/// this device keeps, then the little it is missing from the server.
extension AppModel {
    /// The most of each shelf.
    static let hubPeople = 24
    static let hubCrowd = 6
    static let hubFiles = 60
    static let hubDrafts = 20
    static let readMailKept = 20
    /// How many of the newest threads with files are looked into, and how many of those not
    /// kept yet are read ahead.
    static let hubFileThreads = 40
    static let hubReadAhead = 6

    /// Fills the hub as Search opens: from the device at once, then what it lacked. Disk,
    /// then network.
    func loadSearchHub(in accounts: [Account.ID]) async {
        // Another account's shelves never show while its own are read.
        if searchHub.accounts != accounts { searchHub = SearchHub(accounts: accounts) }
        let epoch = hubEpoch
        async let people = hubPeople(in: accounts)
        async let drafts = hubDrafts(in: accounts)
        async let kept = keptFiles(in: accounts)
        async let last = readThreads(in: accounts)
        let (found, written, files, read) = await (people, drafts, kept, last)
        guard isCurrentHub(epoch, of: accounts) else { return }
        searchHub = SearchHub(accounts: accounts, people: found, files: files.files, drafts: written, read: read)
        async let rows: Void = loadReadRows(in: accounts, epoch: epoch)
        async let ahead = readFilesAhead(files.missing, epoch: epoch)
        async let sent = refreshSentAndDone(of: accounts, epoch: epoch)
        let (_, more, wrote) = await (rows, ahead, sent)
        guard isCurrentHub(epoch, of: accounts) else { return }
        let (morePeople, moreRead) = await (wrote ? hubPeople(in: accounts) : nil, readThreads(in: accounts))
        let moreFiles = more ? await keptFiles(in: accounts).files : nil
        guard isCurrentHub(epoch, of: accounts) else { return }
        if let morePeople { searchHub.people = morePeople }
        if let moreFiles { searchHub.files = moreFiles }
        searchHub.read = moreRead
    }

    /// The shelves of the accounts searched; none while they are still another's.
    var shownHub: SearchHub { searchHub.accounts == searchedAccounts ? searchHub : SearchHub() }

    /// Whether what was read for the hub may still show: the same accounts, and no mail
    /// cleared since.
    private func isCurrentHub(_ epoch: Int, of accounts: [Account.ID]) -> Bool {
        epoch == hubEpoch && searchHub.accounts == accounts
    }

    /// Asks a server for the hub, quietly: a failure is for when the mail itself is opened.
    /// Nil when it failed, or when there is no reason left to ask. Network.
    private func askForHub<T: Sendable>(epoch: Int, _ work: @escaping @Sendable (any MailEngine) throws -> T) async -> T? {
        guard let host, epoch == hubEpoch, !Task.isCancelled, !isOffline, hasNetwork else { return nil }
        let id = UUID()
        // On its own, so clearing the mail can wait for what is already asked (`stopSearchHub`).
        let call = Task { try? await host.call(work) }
        hubCalls[id] = Task { _ = await call.value }
        defer { hubCalls[id] = nil }
        return await call.value
    }

    /// Before mail kept here is erased: nothing more is asked, and what was asked has ended,
    /// so none of it is written again after.
    func stopSearchHub() async {
        hubEpoch += 1
        searchHub = SearchHub()
        for call in hubCalls.values { await call.value }
    }

    /// Whether a list is Trash or Spam, a shared mailbox's too.
    func isBin(_ key: ListingKey) -> Bool {
        switch key.mailbox {
        case .trash, .spam: true
        case .label(let label): [.trash, .spam].contains(sharedFolder(label, in: key.account)?.role)
        default: false
        }
    }

    /// Mail the shelves never show: in Trash or Spam, or waiting in Gatekeeper.
    private func isHeldBack(_ thread: MailThread) -> Bool {
        thread.place == .trash || thread.place == .spam || isWaiting(thread.id)
    }

    // MARK: People

    /// The people the user writes to, whoever they exchanged mail with last first: a shop or
    /// a robot is never answered. Before any mail was sent, those the mail is from most. Disk.
    private func hubPeople(in accounts: [Account.ID]) async -> [FoundPerson] {
        var met: [String: (name: String, last: Date)] = [:]
        for account in accounts {
            for thread in await listed(.sent, of: account) {
                let people = thread.recipients.isEmpty ? [thread.sender].compactMap(\.self) : thread.recipients
                // A mail to a crowd says little about each.
                guard people.count <= Self.hubCrowd else { continue }
                for person in people where !person.email.isEmpty && !isOwnAddress(person.email) && !Self.isMachine(person.email) {
                    let known = met[person.email.lowercased()]
                    met[person.email.lowercased()] = (
                        known.map(\.name).flatMap { $0.isEmpty ? nil : $0 } ?? person.name, max(known?.last ?? .distantPast, thread.date)
                    )
                }
            }
        }
        guard !met.isEmpty else { return await familiarPeople(in: accounts, limit: Self.hubPeople) }
        for (key, listing) in listings where !isBin(key) {
            for thread in listing.threads where accounts.contains(thread.id.account) {
                guard let sender = thread.sender, let known = met[sender.email.lowercased()] else { continue }
                met[sender.email.lowercased()] = (known.name.isEmpty ? sender.name : known.name, max(known.last, thread.date))
            }
        }
        return met.sorted { ($0.value.last, $1.key) > ($1.value.last, $0.key) }.prefix(Self.hubPeople)
            .map { FoundPerson(name: $0.value.name, address: $0.key, organization: "", saved: false) }
    }

    /// Brings Sent and Done up to date once a run for each account: the people written to and
    /// the mail read are there although neither was ever opened. Whether any came. Network.
    private func refreshSentAndDone(of accounts: [Account.ID], epoch: Int) async -> Bool {
        var came = false
        for account in accounts where !sentAsked.contains(account) {
            // Taken before it is asked: Search opened again meanwhile does not ask too.
            sentAsked.insert(account)
            var isWhole = true
            for mailbox in [Mailbox.sent, .done] {
                let asked: Void? = await askForHub(epoch: epoch) { _ = try $0.refreshMailbox(accountId: account, mailbox: mailbox) }
                if asked == nil { isWhole = false } else { came = true }
            }
            // Asked again the next time Search opens.
            if !isWhole { sentAsked.remove(account) }
        }
        return came
    }

    /// An address that answers for a machine: Unsubscribe and the replies of a site write to them.
    nonisolated static func isMachine(_ address: String) -> Bool {
        let local = address.lowercased().prefix { $0 != "@" }.filter { !"-_.".contains($0) }
        return local.hasPrefix("reply+") || local.count > 40
            || ["noreply", "donotreply", "unsubscribe", "notification", "bounce", "newsletter"].contains { local.contains($0) }
    }

    /// A mailbox's threads, as listed or as the device keeps them. Disk.
    private func listed(_ mailbox: Mailbox, of account: Account.ID) async -> [MailThread] {
        if let listing = listings[ListingKey(account: account, mailbox: mailbox)] { return listing.threads }
        let rows = await engine { try $0.cachedThreads(accountId: account, mailbox: mailbox) } ?? []
        let names = labelNames(account)
        return rows.map { MailThread(row: $0, account: account, labelNames: names) }
    }

    // MARK: Files

    /// The files of the newest threads that have some, newest first, and the threads of those
    /// the device does not keep. Disk.
    private func keptFiles(in accounts: [Account.ID]) async -> (files: [FoundFile], missing: [MailThread.ID]) {
        var seen = Set<MailThread.ID>()
        let threads = listings
            .filter { $0.key.mailbox != .drafts && !isBin($0.key) }
            .flatMap(\.value.threads)
            // A message listed on its own is not kept.
            .filter { accounts.contains($0.id.account) && $0.hasAttachments == true && !$0.id.isMessage && !isHeldBack($0) && seen.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
            .prefix(Self.hubFileThreads)
        guard !threads.isEmpty else { return ([], []) }
        let list = Array(threads)
        let read = await engine { engine in
            list.map { thread in
                (try? engine.cachedThread(accountId: thread.id.account, threadId: thread.id.thread))
                    .flatMap(\.self).map { FoundFile.files(in: $0.messages.map(Message.init), of: thread) }
            }
        }
        guard let read else { return ([], []) }
        // The same file sent back and forth in a conversation is one.
        var names = Set<String>()
        let files = read.compactMap(\.self).flatMap(\.self)
            .sorted { $0.date > $1.date }
            .filter { names.insert("\($0.thread.account)\u{1F}\($0.thread.thread)\u{1F}\($0.attachment.name)").inserted }
            .prefix(Self.hubFiles)
        return (Array(files), zip(list, read).filter { $0.1 == nil }.map(\.0.id))
    }

    /// Reads the newest threads with files the device does not keep yet, as `keepAhead` does
    /// for the inbox: not marked read. Whether any came. Network.
    private func readFilesAhead(_ missing: [MailThread.ID], epoch: Int) async -> Bool {
        var came = false
        for id in missing.prefix(Self.hubReadAhead) {
            let read: Void? = await askForHub(epoch: epoch) { _ = try $0.readThread(accountId: id.account, threadId: id.thread) }
            if read != nil { came = true }
        }
        return came
    }

    // MARK: Drafts

    /// The drafts of the accounts, newest first, as listed or as the device keeps them. Disk.
    private func hubDrafts(in accounts: [Account.ID]) async -> [MailThread] {
        var drafts: [MailThread] = []
        for account in accounts {
            drafts += await listed(.drafts, of: account)
        }
        return Array(drafts.sorted { $0.date > $1.date }.prefix(Self.hubDrafts))
    }

    // MARK: Mail read last

    /// The mail read last, newest first: read from the disk once. Disk.
    var readMail: [ReadMail] {
        if let loadedReadMail { return loadedReadMail }
        let read = readMailStore.load()
        loadedReadMail = read
        return read
    }

    /// An opened thread goes first in the mail read last: its ids and the time, nothing of
    /// what it says. Not one that waits in Gatekeeper, which stays there. Disk.
    func noteRead(_ id: MailThread.ID) {
        guard !isWaiting(id) else { return }
        let read = ReadMail(account: id.account, thread: id.thread, at: clock.now())
        keepReadMail(Array(([read] + readMail.filter { $0.id != id }).prefix(Self.readMailKept)))
    }

    /// Forgets the mail read last, of one account or (nil) of all: with the mail kept here. Disk.
    func forgetReadMail(of account: Account.ID? = nil) {
        keepReadMail(account.map { gone in readMail.filter { $0.account != gone } } ?? [])
        readRows = account.map { gone in readRows.filter { $0.key.account != gone } } ?? [:]
        hubEpoch += 1
        searchHub = SearchHub()
        sentAsked = account.map { sentAsked.subtracting([$0]) } ?? []
    }

    private func keepReadMail(_ read: [ReadMail]) {
        loadedReadMail = read
        readMailStore.save(read)
    }

    /// The mail read last with its rows, where they are known; not what is in Trash or Spam.
    /// Then the read mail of the inbox and Done, by its own date: what was read before, or
    /// elsewhere. Disk.
    private func readThreads(in accounts: [Account.ID]) async -> [ReadThread] {
        var before = listings.filter { $0.key.mailbox.isInboxLike }.flatMap(\.value.threads)
        for account in accounts { before += await listed(.done, of: account) }
        let opened = openedThreads(in: accounts)
        var seen = Set(opened.map(\.id))
        let others = before
            .filter { accounts.contains($0.id.account) && !$0.isUnread && !$0.isDraft && !isHeldBack($0) && seen.insert($0.id).inserted }
            .sorted { $0.date > $1.date }
            .prefix(max(Self.readMailKept - opened.count, 0))
        return opened + others.map { ReadThread(thread: $0, at: $0.date) }
    }

    private func openedThreads(in accounts: [Account.ID]) -> [ReadThread] {
        readMail.filter { accounts.contains($0.account) }.compactMap { read in
            guard let thread = hubRow(read.id), !isHeldBack(thread), !shownIn(read.id).contains(where: isBin) else { return nil }
            return ReadThread(thread: thread, at: read.at)
        }
    }

    /// The row of a thread as the lists have it. Never the opened copy of an encrypted one,
    /// whose subject shows only where it is open.
    private func hubRow(_ id: MailThread.ID) -> MailThread? {
        for listing in listings.values {
            if let row = listing.threads.first(where: { $0.id == id }) { return row }
        }
        if let row = readRows[id] ?? snoozedThreads[id.account]?.first(where: { $0.id == id }) { return row }
        guard let thread = opened[id], !thread.messages.contains(where: { $0.protectedSubject != nil }) else { return nil }
        return thread
    }

    /// Before a shelf's thread is opened: one no list has (read long ago, or in Done) is
    /// known by its row, which the reader starts from. Memory.
    func prepareToOpen(_ id: MailThread.ID) {
        guard thread(id) == nil, let row = readRows[id] ?? searchHub.read.first(where: { $0.id == id })?.thread else { return }
        opened[id] = row
    }

    /// Asks the server for the rows of the mail read last that no list here has; one that is
    /// gone is left out. Network.
    private func loadReadRows(in accounts: [Account.ID], epoch: Int) async {
        let unknown = readMail.map(\.id).filter { accounts.contains($0.account) && hubRow($0) == nil }
        for (account, ids) in Dictionary(grouping: unknown, by: \.account) {
            let threads = ids.map(\.thread)
            guard let rows = await askForHub(epoch: epoch, { try $0.threadSummaries(accountId: account, threadIds: threads) }),
                  epoch == hubEpoch else { continue }
            let names = labelNames(account)
            for (id, row) in zip(ids, rows) {
                if let row { readRows[id] = MailThread(row: row, account: account, labelNames: names) }
            }
        }
    }
}
