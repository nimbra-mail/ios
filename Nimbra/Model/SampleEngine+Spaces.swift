import Foundation
import NimbraCore
import Synchronization

/// The sample's Spaces (`spaceBook`), in memory as the engine keeps them: none at first,
/// and the three of the desktop's sample (`NIMBRA_SPACES`) with the demo launch's
/// `-SampleSpaces YES` (`SampleData.spaced`).
nonisolated extension SampleEngine {
    func spaces() -> [NimbraCore.Space] { spaceBook.withLock { $0.spaces } }

    func activeSpace() -> String { spaceBook.withLock { $0.activeID } }

    func spaceAccounts() -> [String] {
        let ids = accounts().filter { !$0.off }.map(\.id)
        return spaceBook.withLock { $0.listed(ids) }
    }

    func spaceDefaultAccount() -> String? {
        let accounts = accounts().filter { !$0.off }.map { (id: $0.id, isDefault: $0.isDefault) }
        return spaceBook.withLock { $0.defaultAccount(accounts) }
    }

    func makeSpace(firstName: String, name: String, icon: String?, color: String?, accountIds: [String]) throws -> String {
        let accounts = accounts()
        return try spaceBook.withLock { book in
            book.pin(accounts.map(\.id))
            return try book.make(firstName: firstName, name: name, icon: icon, color: color, with: accountIds, isOn: accounts.filter { !$0.off }.map(\.id))
        }
    }

    func updateSpace(spaceId: String, name: String, icon: String?, color: String?) throws {
        try spaceBook.withLock { try $0.update(spaceId, name: name, icon: icon, color: color) }
    }

    func removeSpace(spaceId: String) throws {
        let ids = accounts().map(\.id)
        try spaceBook.withLock { book in
            book.pin(ids)
            try book.remove(spaceId)
        }
    }

    func moveSpace(spaceId: String, to: UInt32) throws {
        let ids = accounts().map(\.id)
        try spaceBook.withLock { book in
            book.pin(ids)
            try book.move(spaceId, to: Int(to))
        }
    }

    func setAccountSpace(accountId: String, spaceId: String) throws {
        let ids = accounts().map(\.id)
        try spaceBook.withLock { book in
            book.pin(ids)
            try book.put(accountId, in: spaceId)
        }
    }

    func switchSpace(spaceId: String) throws {
        try spaceBook.withLock { try $0.show(spaceId) }
    }

    func muteSpace(spaceId: String, muted: Bool) throws {
        try spaceBook.withLock { try $0.mute(spaceId, muted) }
    }

    func hideSpaceFromBadge(spaceId: String, hidden: Bool) throws {
        try spaceBook.withLock { try $0.hideFromBadge(spaceId, hidden) }
    }

    /// The accounts the every-account mailboxes list: the Space shown's, as the engine's.
    func listedInSpace(_ accounts: [Account]) -> [Account] {
        let ids = Set(spaceBook.withLock { $0.listed(accounts.map(\.id)) })
        return accounts.filter { ids.contains($0.id) }
    }

    /// Makes the desktop sample's three Spaces over the sample accounts (`SampleData.spaced`):
    /// Work (Blue, briefcase, shown), Personal (Mint, house) and Side project (Orange, rocket).
    func makeSampleSpaces() {
        let palette = AppModel.palette.map(\.hex)
        let color = { (index: Int) in palette.indices.contains(index) ? palette[index] : nil }
        let first = String(localized: "Personal", comment: "Spaces: the name of the first Space, which holds every account, made with the second one.")
        try? spaceBook.withLock { book in
            let work = try book.add(firstName: first, name: String(localized: "Work", comment: "Spaces: the sample mail's work Space (screenshots)."), icon: "briefcase", color: color(6))
            let side = try book.add(firstName: first, name: String(localized: "Side project", comment: "Spaces: the sample mail's third Space (screenshots)."), icon: "rocket", color: color(1))
            if let personal = book.spaces.first?.id {
                try book.update(personal, name: "", icon: "house", color: color(4))
                try book.put(SampleData.personal.id, in: personal)
            }
            try book.put(SampleData.work.id, in: work)
            try book.put(SampleData.press.id, in: side)
            try book.move(work, to: 0)
            try book.show(work)
        }
    }
}
