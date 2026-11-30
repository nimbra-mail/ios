import Foundation
import NimbraCore

/// A row asked about: its account, thread and date. A thread that changes (a new message)
/// comes back with a new date, and is asked about again.
nonisolated struct FilesAsked: Hashable, Sendable {
    let account: Account.ID
    let thread: String
    let dateMs: Int64

    init(_ thread: MailThread) {
        account = thread.id.account
        self.thread = thread.id.thread
        dateMs = thread.date.milliseconds
    }
}

/// Paperclips on Gmail rows, as the Mac app asks for them (`attachment_flags.rs`). Whether a
/// thread has files attached is not in Gmail's rows: it is asked apart from them
/// (`attachmentFlags`, one `has:attachment` list of the same mailbox), in the background
/// once they are listed, so a list never waits for it and the paperclips appear a moment
/// after the rows. Rows of an account with its own servers say it as they are listed.
extension AppModel {
    /// Rows asked about at once: a run of the list as shown, as Gmail's own list reads it.
    static let attachmentRun = 50

    /// Asks, in the background, whether `key`'s Gmail rows that do not say have files
    /// attached, a run at a time, one call at a time for an account. Called after a page of
    /// rows lands, so it costs nothing when all is asked.
    func askAttachmentFlags(_ key: ListingKey) {
        guard let threads = listings[key]?.threads else { return }
        keepAttachmentFlags(in: key)
        let gmail = Set(accounts.filter { $0.kind == .gmail }.map(\.id))
        for account in Set(threads.map(\.id.account)).intersection(gmail) {
            filesWanted[account] = key
            guard filesAsking[account] == nil else { continue }
            filesAsking[account] = Task { await askFiles(account) }
        }
    }

    /// The next run of an account's rows in `threads` (in the order shown) to ask about:
    /// the first of `attachmentRun` with a row that does not say and was not asked about at
    /// its date. The run keeps the rows around the ones that do not know, which Gmail's list
    /// needs.
    static func nextFilesRun(
        _ threads: [MailThread], account: Account.ID, asked: (FilesAsked) -> Bool
    ) -> ArraySlice<MailThread>? {
        let rows = threads.filter { $0.id.account == account }
        return stride(from: 0, to: rows.count, by: attachmentRun)
            .map { rows[$0..<min($0 + attachmentRun, rows.count)] }
            .first { run in run.contains { $0.hasAttachments == nil && !asked(FilesAsked($0)) } }
    }

    /// Asks an account's runs in turn, each once per thread and date, until the listing it
    /// last wanted has none left. A failure (offline) leaves those rows without a paperclip
    /// until they change. Network, at the background's pace.
    private func askFiles(_ account: Account.ID) async {
        defer {
            filesAsking[account] = nil
            filesWanted[account] = nil
        }
        while let key = filesWanted[account], let host,
              let run = Self.nextFilesRun(listings[key]?.threads ?? [], account: account, asked: { filesAsked.keys.contains($0) }) {
            let asked = run.map(FilesAsked.init)
            for row in asked where filesAsked[row] == nil { filesAsked[row] = .some(nil) }
            let ids = asked.map(\.thread)
            let newest = asked.map(\.dateMs).max() ?? 0
            let mailbox = key.mailbox
            guard let flags = try? await host.call({
                try $0.attachmentFlags(accountId: account, mailbox: mailbox, threadIds: ids, newestMs: newest)
            }) else { return }
            for (row, has) in zip(asked, flags) where has != nil { filesAsked[row] = has }
            for key in listings.keys { keepAttachmentFlags(in: key) }
        }
    }

    /// Sets what was found on a listing's rows that do not say.
    private func keepAttachmentFlags(in key: ListingKey) {
        guard let threads = listings[key]?.threads,
              threads.contains(where: { $0.hasAttachments == nil && knownFiles($0) != nil })
        else { return }
        listings[key]?.threads = threads.map { thread in
            var thread = thread
            if thread.hasAttachments == nil { thread.hasAttachments = knownFiles(thread) }
            return thread
        }
    }

    /// What came back for a row at its date, if anything did.
    private func knownFiles(_ thread: MailThread) -> Bool? {
        filesAsked[FilesAsked(thread)] ?? nil
    }
}
