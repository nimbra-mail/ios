import Foundation
import NimbraCore

/// The accounts' order (06 · Mailboxes · Edit accounts): the order is
/// every list of accounts' (Mailboxes, All inboxes, From), as on the Mac.
extension AppModel {
    // MARK: Order

    /// Moves the accounts at `source` before `destination`, as a list's reorder hands
    /// them over (a place in the list before the move). Shown at once, kept by the engine,
    /// and put back as the engine has it when it refuses (the alert says why). The places
    /// count the accounts turned off, as the engine's do.
    func moveAccounts(from source: IndexSet, to destination: Int) async {
        guard let first = source.first, source.count == 1, allAccounts.indices.contains(first) else { return }
        // The engine takes the place after the move.
        let place = destination > first ? destination - 1 : destination
        guard place != first else { return }
        let id = allAccounts[first].id
        allAccounts.move(fromOffsets: source, toOffset: destination)
        await engine(for: id, report: true) { try $0.moveAccount(accountId: id, to: UInt32(place)) }
        await reloadAccounts()
    }
}
