import Foundation
import NimbraCore

/// Empty Trash and Empty Spam, as on the Mac: everything in the bin deleted for good, every
/// page of it, not only the rows listed; every account's under its every-account list.
extension AppModel {
    /// How emptying went.
    nonisolated enum EmptyBinOutcome: Equatable, Sendable {
        /// How many messages it deleted (0: it was empty already).
        case emptied(UInt32)
        /// This Gmail account needs its full mail access first (`grantFullAccess`); what
        /// was not emptied is still there.
        case needsFullAccess(Account.ID)
        /// Refused or offline: said, and what is still there listed again.
        case failed
    }

    /// The bin a mailbox is: Trash or Spam, nil for any other.
    nonisolated static func bin(of mailbox: Mailbox) -> MessageBin? {
        switch mailbox {
        case .trash: .trash
        case .spam: .spam
        default: nil
        }
    }

    /// The accounts a bin's list empties: its own, or every account's.
    func binAccounts(_ key: ListingKey) -> [Account.ID] {
        key.isEveryAccount ? spaceAccounts.map(\.id) : [key.account]
    }

    /// Empties the bin `key` lists, account after account: its rows go at once, and it is
    /// listed again after (a failure too, which leaves the rest where it is). Says how it
    /// went in a toast, as the Mac's notice does. Network, long for a big folder.
    @discardableResult
    func emptyBin(_ key: ListingKey) async -> EmptyBinOutcome {
        guard let host, let bin = Self.bin(of: key.mailbox) else { return .failed }
        let name = key.mailbox == .spam ? String(localized: "Spam") : String(localized: "Trash")
        let emptying = binAccounts(key)
        // Shown: out of the list now, as nothing in it stays.
        listings[key]?.threads.removeAll { emptying.contains($0.id.account) }
        let running = Toast(icon: .trash, text: String(localized: "Emptying \(name)…"), duration: nil)
        show(running)
        var deleted: UInt32 = 0
        var outcome: EmptyBinOutcome?
        for account in emptying {
            do throws(MailError) {
                deleted += try await host.call { try $0.emptyBin(accountId: account, bin: bin) }
                reached(account)
            } catch .needsFullAccess {
                outcome = .needsFullAccess(account)
                break
            } catch {
                handle(error, account: account, report: error != .offline)
                outcome = .failed
                break
            }
        }
        // What the server has now (or, after a failure, what is still there).
        await refreshListing(key)
        for account in emptying { await loadCachedCounts(account) }
        switch outcome {
        case nil where deleted == 0:
            show(Toast(icon: .trash, text: String(localized: "\(name) was already empty."), duration: Toast.telling))
        case nil:
            show(Toast(icon: .trash, text: String(localized: "Deleted \(Int(deleted)) messages from \(name) permanently."), duration: Toast.telling))
        case .failed?:
            show(Toast(icon: .alert, text: String(localized: "\(name) was not emptied"), duration: Toast.telling))
        case .needsFullAccess?:
            if toast?.id == running.id { dismissToast() }
        case .emptied?:
            break
        }
        return outcome ?? .emptied(deleted)
    }
}
