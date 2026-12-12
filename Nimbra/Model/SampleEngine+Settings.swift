import Foundation
import NimbraCore
import Synchronization

/// The sample engine's preferences and signatures, kept in memory as the engine keeps them
/// on disk: the defaults the Mac starts with, and two signatures for the work account.
nonisolated struct SampleSettings {
    var preferences = Preferences.standard
    var signatures: [SignatureInfo] = [
        SignatureInfo(
            id: "sample-signature-work", accountId: SampleData.work.id, name: "Work",
            html: "<div>Luan Gjokaj</div><div>UX Engineer &amp; Designer</div><div><a href=\"https://nimbra.me\">nimbra.me</a></div>",
            isDefault: true
        ),
        SignatureInfo(id: "sample-signature-short", accountId: SampleData.work.id, name: "Short", html: "<div>Luan</div>", isDefault: false),
    ]
    var nextID = 1
    /// What each alias's signature follows, by account then lowercased address; none
    /// there follows the account's default.
    var aliasSignatures: [String: [String: AliasSignatureChoice]] = [:]
    var avatarSources = SampleData.avatarSources
    /// The pictures chosen for the sample accounts (Settings › Accounts). Debug builds
    /// start with one chosen for the work account: `-AccountPicture chosen`.
    var chosenPictures: [String: Data] = DemoLaunch.string("AccountPicture") == "chosen"
        ? [SampleData.work.id: SamplePicture(color: 0x16A979, mark: .person).png(pixels: 256) ?? Data()]
        : [:]
}

nonisolated extension Preferences {
    /// What the engine starts with (`nimbra-core`'s `settings.rs`), as on the Mac.
    static let standard = Preferences(
        notifications: true, originalView: true, loadImages: true, imagesFrom: [], darkEmails: true, markRead: .open,
        checkEverySeconds: 30, undoSendSeconds: 6, quoteReplies: true, doneAfterAnswer: false, badge: true, notificationSound: true,
        newestFirst: false, subjectOwnLine: true, textSize: .default, secureDns: true
    )
}

nonisolated extension SampleEngine {
    func preferences() -> Preferences { settings.withLock { $0.preferences } }

    func setPreferences(preferences: Preferences) throws {
        settings.withLock { $0.preferences = preferences }
    }

    /// The sample mail is not kept on the device: there is nothing to clear.
    func clearKeptMail() {}

    func signatures(accountId: String) -> [SignatureInfo] {
        settings.withLock { $0.signatures.filter { $0.accountId == accountId } }
    }

    func addSignature(accountId: String) throws -> String {
        guard accounts().contains(where: { $0.id == accountId }) else { throw NimbraError.Invalid(message: "There is no such account here.") }
        return settings.withLock { state in
            let id = "sample-signature-\(state.nextID)"
            state.nextID += 1
            let count = state.signatures.count { $0.accountId == accountId }
            state.signatures.append(SignatureInfo(
                id: id, accountId: accountId, name: count == 0 ? "Signature" : "Signature \(count + 1)", html: "", isDefault: count == 0
            ))
            return id
        }
    }

    func updateSignature(signatureId: String, name: String, html: String) throws {
        try settings.withLock { state in
            guard let index = state.signatures.firstIndex(where: { $0.id == signatureId }) else { throw NimbraError.NotFound }
            state.signatures[index].name = name
            state.signatures[index].html = html
        }
    }

    func deleteSignature(signatureId: String) throws {
        settings.withLock { state in
            guard let index = state.signatures.firstIndex(where: { $0.id == signatureId }) else { return }
            let removed = state.signatures.remove(at: index)
            // As the engine does: the default falls back to the account's first.
            if removed.isDefault, let first = state.signatures.firstIndex(where: { $0.accountId == removed.accountId }) {
                state.signatures[first].isDefault = true
            }
        }
    }

    func setDefaultSignature(accountId: String, signatureId: String?) throws {
        settings.withLock { state in
            for index in state.signatures.indices where state.signatures[index].accountId == accountId {
                state.signatures[index].isDefault = state.signatures[index].id == signatureId
            }
        }
    }

    func signatureFor(accountId: String, from: String?) -> SignatureInfo? {
        let choice = from.map { aliasSignature(accountId: accountId, address: $0) }
        let signatures = signatures(accountId: accountId)
        guard let choice, !choice.followsAccount else { return signatures.first(where: \.isDefault) }
        return choice.signatureId.flatMap { id in signatures.first { $0.id == id } }
    }

    func aliasSignature(accountId: String, address: String) -> AliasSignatureChoice {
        let follows = AliasSignatureChoice(followsAccount: true, signatureId: nil)
        let choice = settings.withLock { $0.aliasSignatures[accountId]?[address.lowercased()] } ?? follows
        // A chosen signature that is gone follows the account again, as the engine does.
        if let id = choice.signatureId, !signatures(accountId: accountId).contains(where: { $0.id == id }) { return follows }
        return choice
    }

    func setAliasSignature(accountId: String, address: String, followAccount: Bool, signatureId: String?) throws {
        settings.withLock { state in
            state.aliasSignatures[accountId, default: [:]][address.lowercased()] =
                followAccount ? nil : AliasSignatureChoice(followsAccount: false, signatureId: signatureId)
        }
    }

    /// The sample Gmail signature for the address, as Gmail would hand it over.
    func importGmailSignature(accountId: String, address: String) throws -> String {
        let id = try addSignature(accountId: accountId)
        try updateSignature(signatureId: id, name: address, html: "<div>Luan Gjokaj</div><div>\(address)</div>")
        let own = accounts().first { $0.id == accountId }?.email.caseInsensitiveCompare(address) == .orderedSame
        if own {
            try setDefaultSignature(accountId: accountId, signatureId: id)
        } else {
            try setAliasSignature(accountId: accountId, address: address, followAccount: false, signatureId: id)
        }
        tookGmailSignature(accountId: accountId, address: address, own: own)
        return id
    }
}
