import Foundation
import NimbraCore
import Synchronization

/// The sample's Gatekeeper calls, answered as the engine does.
nonisolated extension SampleEngine {
    func screenerOn(accountId: String) throws -> Bool {
        state.withLock { $0.gatekeeper.on.contains(accountId) }
    }

    func setScreener(accountId: String, on: Bool) throws {
        state.withLock { state in
            if on { return state.gatekeeper.turnOn(accountId) }
            state.gatekeeper.on.remove(accountId)
            state.items += state.gatekeeper.held.filter { $0.thread.id.account == accountId }
            state.gatekeeper.held.removeAll { $0.thread.id.account == accountId }
        }
    }

    func screenerWaiting(accountId: String?) throws -> [NimbraCore.ThreadRow] {
        let shown = accountId.map { [$0] } ?? listedInSpace(state.withLock { $0.accounts.filter { !$0.isOff } }).map(\.id)
        return state.withLock { state in
            state.gatekeeper.held
                .filter { shown.contains($0.thread.id.account) }
                .sorted { $0.thread.date > $1.thread.date }
                .map { item in
                    var row = Self.row(item)
                    row.accountId = item.thread.id.account
                    return row
                }
        }
    }

    func checkScreener(accountId: String?) throws -> [NimbraCore.ThreadRow] {
        if offline { throw NimbraError.Offline }
        return try screenerWaiting(accountId: accountId)
    }

    func letSenderIn(accountId: String, address: String) throws {
        state.withLock { state in
            let items = state.gatekeeper.take(account: accountId, address: address)
            state.items += items
            state.gatekeeper.answers[Self.answerKey(accountId, address)] = .init(accepted: true, items: items)
        }
    }

    func blockWaitingSender(accountId: String, address: String) throws {
        if offline { throw NimbraError.Offline }
        let items = state.withLock { state in
            let items = state.gatekeeper.take(account: accountId, address: address)
            state.gatekeeper.answers[Self.answerKey(accountId, address)] = .init(accepted: false, items: items)
            state.items += items
            return items
        }
        try blockSender(accountId: accountId, address: address, threadId: nil, from: .inbox)
        for item in items {
            try moveToLabel(accountId: accountId, threadId: item.thread.id.thread, labelId: Self.labelID(AppModel.blockedLabel), from: .inbox)
        }
    }

    func undoSenderAnswer(accountId: String, address: String) throws {
        try state.withLock { state in
            guard let answer = state.gatekeeper.answers.removeValue(forKey: Self.answerKey(accountId, address)) else { throw NimbraError.NotFound }
            let ids = Set(answer.items.map(\.thread.id))
            state.items.removeAll { ids.contains($0.thread.id) }
            state.filed.removeAll { ids.contains($0.thread.id) }
            if !answer.accepted { state.blocked[accountId]?.removeAll { $0.caseInsensitiveCompare(address) == .orderedSame } }
            state.gatekeeper.held += answer.items
        }
    }

    private static func answerKey(_ account: String, _ address: String) -> String {
        "\(account) \(address.lowercased())"
    }
}
