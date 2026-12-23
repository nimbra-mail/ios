import Foundation
import Observation

/// The colours picked behind people's initials (Avatar color), as the engine keeps them, by
/// address. An avatar says it shows an address (`show`) and draws `of` it; the addresses of
/// one frame are read together, each once.
@Observable
final class AvatarColors {
    private var picked: [String: String] = [:]
    @ObservationIgnored private var host: EngineHost?
    @ObservationIgnored private var asked: Set<String> = []
    @ObservationIgnored private var toAsk: Set<String> = []
    @ObservationIgnored private var asking: Task<Void, Never>?
    /// Picked while a read was under way, whose answer may be older.
    @ObservationIgnored private var pickedMeanwhile: Set<String> = []

    /// The engine the colours come from, once it is open.
    func attach(_ host: EngineHost) {
        self.host = host
        ask()
    }

    /// The colour picked for `address` (`#rrggbb`); nil for the one its address gives.
    func of(_ address: String) -> String? {
        picked[Self.key(address)]
    }

    /// An avatar shows `address`: its colour is read, once.
    func show(_ address: String) {
        let key = Self.key(address)
        guard key.contains("@"), asked.insert(key).inserted else { return }
        toAsk.insert(key)
        ask()
    }

    /// Every colour is read again: a settings backup brought its own.
    func readAgain() {
        toAsk.formUnion(asked)
        ask()
    }

    func put(_ address: String, _ color: String?) {
        let key = Self.key(address)
        asked.insert(key)
        toAsk.remove(key)
        if asking != nil { pickedMeanwhile.insert(key) }
        picked[key] = color
    }

    /// Returns once nothing is being read.
    func settled() async {
        while let asking { await asking.value }
    }

    private func ask() {
        guard let host, asking == nil, !toAsk.isEmpty else { return }
        asking = Task { [weak self] in
            // The other avatars of this frame join the same read.
            await Task.yield()
            await self?.read(from: host)
        }
    }

    private func read(from host: EngineHost) async {
        defer { asking = nil }
        while !toAsk.isEmpty {
            let keys = Array(toAsk)
            toAsk = []
            pickedMeanwhile = []
            let found: [String?]
            do throws(MailError) {
                found = try await host.call { engine in keys.map { engine.avatarColor(address: $0) } }
            } catch {
                // Asked again the next time they show.
                asked.subtract(keys)
                return
            }
            for (key, color) in zip(keys, found) where picked[key] != color && !pickedMeanwhile.contains(key) {
                picked[key] = color
            }
        }
    }

    private static func key(_ address: String) -> String {
        address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Whose colour the initials on mail from `address` have: the account's own on the
    /// user's mail from one of its aliases, when the mail is `vouched` for (their own copy,
    /// or passed), as their picture shows; else the address. A forged "From: me" keeps to
    /// its own. `own`: each account's addresses, its own first.
    nonisolated static func address(_ address: String, vouched: Bool, own: [[String]]) -> String {
        guard vouched else { return address }
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let account = own.first { addresses in
            addresses.contains { $0.caseInsensitiveCompare(trimmed) == .orderedSame }
        }
        return account?.first ?? address
    }
}

extension AppModel {
    /// Colours `address`'s initials wherever they show, one of `palette`'s, or nil for the
    /// colour the address gives. Shown at once, put back when it is refused. Disk.
    func setAvatarColor(_ address: String, _ color: String?) async {
        let before = avatarColors.of(address)
        guard before != color else { return }
        avatarColors.put(address, color)
        let kept: Void? = await engine(report: true) { try $0.setAvatarColor(address: address, color: color) }
        if kept == nil { avatarColors.put(address, before) }
    }

    /// Whose colour a message's sender wears (`AvatarColors.address`).
    func avatarColorAddress(_ address: String, vouched: Bool) -> String {
        AvatarColors.address(address, vouched: vouched, own: allAccounts.map(\.addresses))
    }
}
