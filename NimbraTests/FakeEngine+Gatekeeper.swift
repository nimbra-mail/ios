import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// The Gatekeeper calls, kept as the engine keeps them, each change recorded.
nonisolated extension FakeEngine {
    func screenerOn(accountId: String) throws -> Bool {
        try failing("screenerOn")
        return state.withLock { $0.screening.contains(accountId) }
    }

    func setScreener(accountId: String, on: Bool) throws {
        try record("setScreener \(accountId) \(on)", "setScreener")
        state.withLock { state in
            if on { state.screening.insert(accountId) } else {
                state.screening.remove(accountId)
                state.held[accountId] = nil
            }
        }
    }

    func screenerWaiting(accountId: String?) throws -> [NimbraCore.ThreadRow] {
        try failing("screenerWaiting")
        let shown = accountId.map { [$0] } ?? spaceAccounts()
        let (rows, gate, started) = state.withLock { state in
            let rows = shown.flatMap { account in
                (state.held[account] ?? []).map { row in
                    var row = row
                    row.accountId = account
                    return row
                }
            }
            return (rows.sorted { $0.timestampMs > $1.timestampMs }, state.heldGate, state.heldStarted)
        }
        started?.yield()
        gate?.wait()
        return rows
    }

    func checkScreener(accountId: String?) throws -> [NimbraCore.ThreadRow] {
        try record("checkScreener", "checkScreener")
        state.withLock { state in
            if let fresh = state.heldFresh { state.held = fresh }
        }
        return try screenerWaiting(accountId: accountId)
    }

    func letSenderIn(accountId: String, address: String) throws {
        try record("letSenderIn \(accountId) \(address)", "letSenderIn")
        state.withLock { state in
            let key = ListingKey(account: accountId, mailbox: .inbox)
            let taken = Self.take(accountId, address, in: &state)
            state.cached[key, default: []] += taken
            state.fresh[key]?.threads += taken
            state.allInboxes += taken.map { row in
                var row = row
                row.accountId = accountId
                return row
            }
        }
    }

    func blockWaitingSender(accountId: String, address: String) throws {
        try record("blockWaitingSender \(accountId) \(address)", "blockWaitingSender")
        state.withLock { state in
            _ = Self.take(accountId, address, in: &state)
            state.blocked[accountId, default: []].append(address)
        }
    }

    func undoSenderAnswer(accountId: String, address: String) throws {
        try record("undoSenderAnswer \(accountId) \(address)", "undoSenderAnswer")
        state.withLock { state in
            let rows = state.answeredHeld.removeValue(forKey: "\(accountId) \(address.lowercased())") ?? []
            let (ids, key) = (Set(rows.map(\.id)), ListingKey(account: accountId, mailbox: .inbox))
            state.cached[key]?.removeAll { ids.contains($0.id) }
            state.fresh[key]?.threads.removeAll { ids.contains($0.id) }
            state.allInboxes.removeAll { $0.accountId == accountId && ids.contains($0.id) }
            state.blocked[accountId]?.removeAll { $0.lowercased() == address.lowercased() }
            state.held[accountId, default: []] += rows
        }
    }

    private static func take(_ account: String, _ address: String, in state: inout State) -> [NimbraCore.ThreadRow] {
        let taken = (state.held[account] ?? []).filter { $0.senderAddress?.lowercased() == address.lowercased() }
        state.held[account]?.removeAll { $0.senderAddress?.lowercased() == address.lowercased() }
        state.answeredHeld["\(account) \(address.lowercased())"] = taken
        return taken
    }
}
