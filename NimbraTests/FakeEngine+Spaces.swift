import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// The Space calls, kept as the engine keeps them (`SpaceBook`), each change recorded.
nonisolated extension FakeEngine {
    func spaces() -> [NimbraCore.Space] { state.withLock { $0.spaceBook.spaces } }

    func activeSpace() -> String { state.withLock { $0.spaceBook.activeID } }

    func spaceAccounts() -> [String] {
        state.withLock { state in state.spaceBook.listed(state.accounts.filter { !$0.off }.map(\.id)) }
    }

    func spaceDefaultAccount() -> String? {
        state.withLock { state in state.spaceBook.defaultAccount(state.accounts.filter { !$0.off }.map { (id: $0.id, isDefault: $0.isDefault) }) }
    }

    func makeSpace(firstName: String, name: String, icon: String?, color: String?, accountIds: [String]) throws -> String {
        try record("makeSpace \(firstName) \(name)", "makeSpace")
        return try state.withLock { state in
            state.spaceBook.pin(state.accounts.map(\.id))
            return try state.spaceBook.make(firstName: firstName, name: name, icon: icon, color: color, with: accountIds, isOn: state.accounts.filter { !$0.off }.map(\.id))
        }
    }

    func updateSpace(spaceId: String, name: String, icon: String?, color: String?) throws {
        try record("updateSpace \(spaceId) \(name)", "updateSpace")
        try state.withLock { try $0.spaceBook.update(spaceId, name: name, icon: icon, color: color) }
    }

    func removeSpace(spaceId: String) throws {
        try record("removeSpace \(spaceId)", "removeSpace")
        try state.withLock { state in
            state.spaceBook.pin(state.accounts.map(\.id))
            try state.spaceBook.remove(spaceId)
        }
    }

    func moveSpace(spaceId: String, to: UInt32) throws {
        try record("moveSpace \(spaceId) \(to)", "moveSpace")
        try state.withLock { state in
            state.spaceBook.pin(state.accounts.map(\.id))
            try state.spaceBook.move(spaceId, to: Int(to))
        }
    }

    func setAccountSpace(accountId: String, spaceId: String) throws {
        try record("setAccountSpace \(accountId) \(spaceId)", "setAccountSpace")
        try state.withLock { state in
            state.spaceBook.pin(state.accounts.map(\.id))
            try state.spaceBook.put(accountId, in: spaceId)
        }
    }

    func switchSpace(spaceId: String) throws {
        try record("switchSpace \(spaceId)", "switchSpace")
        try state.withLock { try $0.spaceBook.show(spaceId) }
    }

    func muteSpace(spaceId: String, muted: Bool) throws {
        try record("muteSpace \(spaceId) \(muted)", "muteSpace")
        try state.withLock { try $0.spaceBook.mute(spaceId, muted) }
    }

    func hideSpaceFromBadge(spaceId: String, hidden: Bool) throws {
        try record("hideSpaceFromBadge \(spaceId) \(hidden)", "hideSpaceFromBadge")
        try state.withLock { try $0.spaceBook.hideFromBadge(spaceId, hidden) }
    }
}
