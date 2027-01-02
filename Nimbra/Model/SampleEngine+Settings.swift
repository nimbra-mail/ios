import Foundation
import NimbraCore
import Synchronization

/// The sample engine's preferences and signatures, kept in memory as the engine keeps them
/// on disk: the defaults the Mac starts with, and two signatures for the work account.
nonisolated struct SampleSettings {
    /// The defaults, with the demo launch's `-ReaderImages off`, `-BadgeAllFolders YES` and
    /// `-NotifyAllFolders YES`.
    var preferences: Preferences = {
        var preferences = Preferences.standard
        if DemoLaunch.string("ReaderImages") == "off" { preferences.readerImages = false }
        if DemoLaunch.bool("BadgeAllFolders") { preferences.badgeAllFolders = true }
        if DemoLaunch.bool("NotifyAllFolders") { preferences.notifyAllFolders = true }
        if DemoLaunch.bool("GroupBySender") { preferences.groupBySender = true }
        if DemoLaunch.string("StarredSenders") != nil { preferences.starredSendersOn = true }
        if DemoLaunch.bool("CollapseStarred") { preferences.collapseStarred = true }
        return preferences
    }()
    var signatures: [SignatureInfo] = [
        SignatureInfo(
            id: "sample-signature-work", accountId: SampleData.work.id, name: "Work",
            html: "<div>Luan Gjokaj</div><div>UX Engineer &amp; Designer</div><div><a href=\"https://nimbra.me\">nimbra.me</a></div>",
            isDefault: true
        ),
        SignatureInfo(id: "sample-signature-short", accountId: SampleData.work.id, name: "Short", html: "<div>Luan</div>", isDefault: false),
    ]
    var nextID = 1
    /// The demo launch's `-StarredSenders a@example.com,b@example.com` (`none`: on, no one yet).
    var starredSenders: [StarredSenderEntry] = (DemoLaunch.string("StarredSenders") ?? "")
        .split(separator: ",").filter { $0 != "none" }
        .map { StarredSenderEntry(address: String($0), sinceMs: 0) }
    /// What each alias's signature follows, by account then lowercased address; none
    /// there follows the account's default.
    var aliasSignatures: [String: [String: AliasSignatureChoice]] = [:]
    var avatarSources = SampleData.avatarSources
    /// The colours picked behind people's initials, by lowercased address.
    var avatarColors: [String: String] = [:]
    /// The pictures added to signatures, by their `nimbra-sig:` address.
    var signaturePictures: [String: Data] = [:]
    /// Label colours by account then label id (`setLabelColor`), the sample's to start.
    var labelColors: [String: [String: String]] = SampleData.labelColors.mapValues { colors in
        Dictionary(uniqueKeysWithValues: colors.map { (SampleEngine.labelID($0.key), $0.value) })
    }
    /// Accounts whose kept mail was cleared (`clearAccountMail`): they take less.
    var clearedAccounts: Set<String> = []
    /// What `countUnreadElsewhere` last counted, by account, for the badge.
    var unreadElsewhere: [String: UInt32] = [:]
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
    func clearKeptMail() {
        settings.withLock { $0.clearedAccounts = Set(accounts().map(\.id)) }
    }

    // MARK: Storage

    /// What the sample accounts would take: a few megabytes each, less once cleared.
    func storage() -> [AccountStorage] {
        let cleared = settings.withLock { $0.clearedAccounts }
        return accounts().enumerated().map { index, account in
            let bytes: UInt64 = cleared.contains(account.id) ? 96 * 1024 : UInt64(48_300_000 / (index + 1))
            return AccountStorage(accountId: account.id, bytes: bytes)
        }
    }

    func clearAccountMail(accountId: String) throws {
        guard accounts().contains(where: { $0.id == accountId }) else { throw NimbraError.Invalid(message: "There is no such account here.") }
        settings.withLock { _ = $0.clearedAccounts.insert(accountId) }
    }

    // MARK: Label colours

    func setLabelColor(accountId: String, labelId: String, color: String?) throws -> NimbraCore.Label {
        guard let label = try labels(accountId: accountId).first(where: { $0.id == labelId }) else { throw NimbraError.NotFound }
        let kept = color.flatMap(Self.paletteColor)
        settings.withLock { $0.labelColors[accountId, default: [:]][labelId] = kept }
        return NimbraCore.Label(id: label.id, name: label.name, color: kept)
    }

    /// The label colours kept for an account, by label id.
    func labelColors(_ accountId: String) -> [String: String] {
        settings.withLock { $0.labelColors[accountId] ?? [:] }
    }

    /// `color` when it is one of the palette's (any case), in lower case; else nil, as
    /// the engine takes any other.
    static func paletteColor(_ color: String) -> String? {
        let color = color.lowercased()
        return AppModel.palette.contains { $0.hex == color } ? color : nil
    }

    // MARK: Avatar colours

    func avatarColor(address: String) -> String? {
        settings.withLock { $0.avatarColors[SystemContact.normalized(address)] }
    }

    func setAvatarColor(address: String, color: String?) throws {
        let kept = color.flatMap(Self.paletteColor)
        settings.withLock { $0.avatarColors[SystemContact.normalized(address)] = kept }
    }

    // MARK: Pictures in signatures

    /// Keeps the file as it is, for as long as the app runs: the engine would make it small.
    func addSignaturePicture(bytes: Data) throws -> KeptSignaturePicture {
        guard let size = SignaturePictures.pixels(bytes) else {
            throw NimbraError.Invalid(message: "the file is not a PNG, JPEG, GIF or WebP picture")
        }
        return settings.withLock { state in
            let id = String(format: "%064x", state.signaturePictures.count + 1)
            let src = SignaturePictures.scheme + id
            state.signaturePictures[src] = bytes
            return KeptSignaturePicture(id: id, src: src, width: UInt32(size.width), height: UInt32(size.height))
        }
    }

    func signaturePictureDataUri(src: String) -> String? {
        let bytes = settings.withLock { $0.signaturePictures[src] }
        return bytes.map { "data:\(RemoteImageScheme.mimeType($0));base64,\($0.base64EncodedString())" }
    }

    func signatureHtmlShown(html: String) -> String {
        let sources = settings.withLock { Array($0.signaturePictures.keys) }
        return sources.reduce(html) { shown, src in
            shown.replacingOccurrences(of: src, with: signaturePictureDataUri(src: src) ?? "")
        }
    }

    // MARK: Backup

    /// The sample's backup: its accounts' addresses, nicknames and colours, as JSON.
    func exportSettings() throws -> Data {
        let accounts = accounts().map { ["email": $0.email, "nickname": $0.nickname, "color": $0.color ?? ""] }
        return try JSONSerialization.data(withJSONObject: ["nimbra": "settings", "format": 1, "accounts": accounts], options: [.sortedKeys])
    }

    /// Reads a backup as the engine would: a file that is not one is `Invalid`.
    func reviewSettingsBackup(bytes: Data) throws -> BackupReview {
        guard bytes.count <= AppModel.backupMaxBytes else {
            throw NimbraError.Invalid(message: "This file is too large to be a Nimbra settings backup.")
        }
        guard let object = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any], object["nimbra"] as? String == "settings",
              let listed = object["accounts"] as? [[String: Any]] else {
            throw NimbraError.Invalid(message: "This file is not a Nimbra settings backup.")
        }
        let here = Set(accounts().map { $0.email.lowercased() })
        let emails = listed.compactMap { $0["email"] as? String }
        return BackupReview(
            accounts: emails.filter { here.contains($0.lowercased()) },
            added: [],
            missing: emails.filter { !here.contains($0.lowercased()) }
        )
    }

    /// The sample keeps nothing from a backup: it says what it would have done.
    func importSettingsBackup(bytes: Data) throws -> BackupReview {
        try reviewSettingsBackup(bytes: bytes)
    }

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
