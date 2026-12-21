import Foundation
import NimbraCore

/// Sent copies an IMAP account kept: when its server took a message but could not put
/// the copy in Sent then (no Sent folder, a refused copy), the engine keeps the copy on the
/// device and files it later (`fileSentCopies`), never sending the message again. That
/// happens after a mail check, at most every few minutes per account, and whenever Sent is
/// opened or pulled to refresh. Gmail, Microsoft and JMAP file their own copies.
extension AppModel {
    /// How often a mail check files an account's kept copies, at most.
    static let fileSentCopiesEvery: TimeInterval = 5 * 60

    /// After a mail check got through: files `account`'s kept copies in Sent in the
    /// background, at most every `fileSentCopiesEvery`, and lists Sent again where it is
    /// listed when something was filed.
    func fileSentCopies(afterCheckOf account: Account.ID) {
        guard claimFiling(account, checked: true) else { return }
        Task {
            guard await fileSentCopies(account) else { return }
            let own = ListingKey(account: account, mailbox: .sent)
            if listings[own] != nil { await refresh(own) }
            if listings[.every(.sent)] != nil { await refreshEvery(.sent) }
        }
    }

    /// Sent was opened or pulled to refresh (one account's, or every account's in the
    /// Space): files the copies its accounts kept now, then lists it again when something
    /// was filed. Call it once Sent is listed, so it shows at once.
    func fileSentCopies(shownIn key: ListingKey) async {
        guard key.mailbox == .sent else { return }
        let accounts = (key.isEveryAccount ? spaceAccounts.map(\.id) : [key.account])
            .filter { claimFiling($0, checked: false) }
        guard !accounts.isEmpty else { return }
        let filed = await withTaskGroup(of: Bool.self, returning: Bool.self) { group in
            for account in accounts {
                group.addTask { await self.fileSentCopies(account) }
            }
            var filed = false
            for await one in group where one { filed = true }
            return filed
        }
        guard filed else { return }
        if key.isEveryAccount { await refreshEvery(.sent) } else { await refresh(key) }
    }

    /// Whether to file `account`'s copies now: an IMAP account, not filing already, and
    /// after a check, not tried within `fileSentCopiesEvery`. Marks it as filing.
    private func claimFiling(_ account: Account.ID, checked: Bool) -> Bool {
        guard host != nil, self.account(account)?.kind == .imap else { return false }
        let now = clock.now()
        if checked, let tried = sentCopiesTried[account], now.timeIntervalSince(tried) < Self.fileSentCopiesEvery {
            return false
        }
        guard filingSentCopies.insert(account).inserted else { return false }
        sentCopiesTried[account] = now
        return true
    }

    /// Files the copies `account` kept, off the main actor (`claimFiling` first). Whether
    /// any were kept. Quiet: a failure leaves them kept for the next try. Network.
    private func fileSentCopies(_ account: Account.ID) async -> Bool {
        defer { filingSentCopies.remove(account) }
        guard let host else { return false }
        let filed = try? await host.call { try $0.fileSentCopies(accountId: account) }
        return filed != nil
    }

    /// `said` (that mail went), with a quiet note when its copy is not in Sent yet: kept on
    /// this iPhone to be filed later, or not confirmed. Nothing more where the provider
    /// files it, or the copy is there.
    static func withCopyNote(_ said: String, _ copy: SentCopy?) -> String {
        guard let note = copyNote(copy) else { return said }
        return said + " " + note
    }

    /// The note `withCopyNote` adds, if any.
    static func copyNote(_ copy: SentCopy?) -> String? {
        switch copy {
        case .savedLocally: String(localized: "Nimbra keeps a copy and files it in Sent when the server allows it.")
        case .unconfirmed: String(localized: "Nimbra could not check that Sent has a copy.")
        case .providerManaged, .confirmed, nil: nil
        }
    }

    /// Scheduled messages whose server never answered (`ScheduledOutcome.unknown`): they
    /// may have gone, so they are not sent again by themselves and stay in Drafts.
    static func maybeSentScheduled(_ reports: [ScheduledReport]) -> String {
        if reports.count == 1, let report = reports.first {
            return String(localized: "\(quoted(report.subject)) may already be sent: check Sent before sending it again.")
                + " " + whereNow(inDrafts: true)
        }
        return String(localized: "\(reports.count) scheduled messages may already be sent: check Sent before sending them again. They are in Drafts.")
    }
}
