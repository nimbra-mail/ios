import Foundation
import NimbraCore

// The keys and certificates themselves (Settings › an account › Security, Settings › Keys, and
// Add key under a message), as the Mac's. Secret keys live in the Keychain through the engine.
// A passphrase, a password, a secret key and a backup are only ever passed on to the engine, or
// from it to the file the person picked: never kept in the app's state, logged, or put in an
// error.

/// What an account signs and encrypts with (Settings › an account › Security).
nonisolated struct AccountKeys: Equatable, Sendable {
    var security: AccountSecurity
    var openpgp: OpenPgpKey?
    var certificate: SecurityCertificate?
}

/// What became of a key or certificate being imported.
nonisolated enum KeyImporting: Equatable, Sendable {
    case added
    /// It is protected with a passphrase: asked for once, with the same file.
    case needsPassphrase
    /// Not taken: why, shown where it was picked.
    case refused(String)
}

/// A key of the book and, when it took another's place, the one it had before.
nonisolated struct BookKey: Equatable, Sendable {
    var known: KnownOpenPgpKey
    var before: KnownOpenPgpKey?
    /// One of the accounts' own.
    var isOwn = false
}

private nonisolated extension MailEngine {
    /// The accounts' own keys' fingerprints; one that cannot be read is left out.
    func ownFingerprints(_ accounts: [Account.ID]) -> Set<String> {
        Set(accounts.compactMap { ((try? openpgpKey(accountId: $0)) ?? nil)?.fingerprint })
    }
}

extension AppModel {
    // MARK: An account's

    /// Reads what the account has; nil when the Keychain refused, which the page says: an
    /// account whose key cannot be read is never shown as one without a key. Keychain.
    @discardableResult
    func loadKeys(_ account: Account.ID) async -> AccountKeys? {
        guard let host else { return nil }
        do throws(MailError) {
            let keys = try await host.call { engine in
                // One that was refused before (the iPhone locked) is asked for again.
                engine.refreshOpenpgpKey(accountId: account)
                return AccountKeys(
                    security: try engine.accountSecurity(accountId: account), openpgp: try engine.openpgpKey(accountId: account),
                    certificate: try engine.smimeCertificate(accountId: account)
                )
            }
            accountKeys[account] = keys
            keysRefused[account] = nil
            return keys
        } catch {
            handle(error, account: account, report: false)
            accountKeys[account] = nil
            keysRefused[account] = error.message
            return nil
        }
    }

    /// Runs `work` on the account's keys and reads them again; whether it worked (an alert says
    /// why not).
    private func changeKeys(_ account: Account.ID, _ work: @escaping @Sendable (any MailEngine) throws -> Void) async -> Bool {
        let done: Void? = await engine(for: account, report: true, work: work)
        await loadKeys(account)
        return done != nil
    }

    /// Make a key: only for an account without one, never in place of one. Keychain.
    @discardableResult
    func makeKey(_ account: Account.ID) async -> Bool {
        await changeKeys(account) { engine in
            guard try engine.openpgpKey(accountId: account) == nil else { return }
            _ = try engine.generateOpenpgpKey(accountId: account)
        }
    }

    /// Imports the account's own secret key; `passphrase` unlocks it once (none typed is
    /// none). Keychain.
    func importKey(_ account: Account.ID, bytes: Data, passphrase: String) async -> KeyImporting {
        let result = await importing(.openPgp, account) {
            _ = try $0.importOpenpgpKey(accountId: account, bytes: bytes, passphrase: passphrase.isEmpty ? nil : passphrase)
        }
        if result == .added { await loadKeys(account) }
        return result
    }

    /// Imports the account's S/MIME certificate with its private key. A file that is no
    /// `.p12` at all is said to be one, rather than a wrong password. Keychain.
    func importCertificate(_ account: Account.ID, p12: Data, password: String) async -> KeyImporting {
        guard KeyFile.isPKCS12(p12) else { return .refused(MailError.keyImportMessage(.unreadable, .smime)) }
        let result = await importing(.smime, account) {
            _ = try $0.importSmimeCertificate(accountId: account, p12: p12, password: password)
        }
        if result == .added { await loadKeys(account) }
        return result
    }

    private func importing(
        _ scheme: SecurityScheme, _ account: Account.ID?, _ work: @escaping @Sendable (any MailEngine) throws -> Void
    ) async -> KeyImporting {
        do throws(MailError) {
            guard let host else { throw .notFound }
            try await host.call(work)
            return .added
        } catch {
            if case .keyImport(let problem) = error {
                if problem == .needsPassphrase { return .needsPassphrase }
                return .refused(MailError.keyImportMessage(problem, scheme))
            }
            handle(error, account: account, report: false)
            return .refused(error.message)
        }
    }

    @discardableResult
    func removeKey(_ account: Account.ID) async -> Bool {
        await changeKeys(account) { try $0.removeOpenpgpKey(accountId: account) }
    }

    @discardableResult
    func removeCertificate(_ account: Account.ID) async -> Bool {
        await changeKeys(account) { try $0.removeSmimeCertificate(accountId: account) }
    }

    /// What the account's new messages ask for. Those being written keep what they ask. Disk.
    func setDefaultProtection(sign: Bool, encrypt: Bool, for account: Account.ID) async {
        // The switch moves at once, and back when it is refused (`changeKeys` reads again).
        accountKeys[account]?.security.protection.sign = sign
        accountKeys[account]?.security.protection.encrypt = encrypt
        _ = await changeKeys(account) { try $0.setDefaultProtection(accountId: account, sign: sign, encrypt: encrypt) }
    }

    /// New mail uses: OpenPGP or S/MIME, for an account with both. Disk.
    func chooseScheme(_ scheme: SecurityScheme, for account: Account.ID) async {
        _ = await changeKeys(account) { try $0.chooseSecurityScheme(accountId: account, scheme: scheme) }
    }

    /// The account's public key, or with `backup` its secret key locked with `passphrase` (none
    /// typed is none), for the file the person picks: made only when they ask, in memory alone.
    /// Nil, with why in the alert, when it cannot be had. Keychain.
    func keyFile(_ account: Account.ID, backup: Bool, passphrase: String = "") async -> KeyFile? {
        await engine(for: account, report: true) { engine -> KeyFile in
            let armored = backup
                ? try engine.exportOpenpgpBackup(accountId: account, passphrase: passphrase.isEmpty ? nil : passphrase)
                : try engine.exportOpenpgpPublicKey(accountId: account)
            guard let armored, let key = try engine.openpgpKey(accountId: account) else {
                throw MailError.protection(.noKey(scheme: .openPgp))
            }
            return KeyFile(name: KeyFile.name(key.fingerprint, backup: backup), bytes: Data(armored.utf8))
        }
    }

    // MARK: People's (Settings › Keys)

    /// Reads the key book, the accounts' own keys aside. Disk.
    func loadKeyBook() async {
        let ids = allAccounts.map(\.id)
        let read = await engine { engine -> [KnownOpenPgpKey] in
            let own = engine.ownFingerprints(ids)
            return engine.openpgpBook().filter { !own.contains($0.key.fingerprint) }
        }
        if let read { keyBook = read }
    }

    /// The book's entry for a fingerprint; nil when it has none. Disk.
    func bookKey(_ fingerprint: String) async -> BookKey? {
        let ids = allAccounts.map(\.id)
        let read = await engine { engine -> BookKey? in
            guard let known = engine.openpgpKnownKey(fingerprint: fingerprint) else { return nil }
            return BookKey(
                known: known, before: known.trust == .changed ? engine.openpgpKeyBefore(fingerprint: fingerprint) : nil,
                isOwn: engine.ownFingerprints(ids).contains(known.key.fingerprint)
            )
        }
        return read ?? nil
    }

    /// Import a public key: other people's, from a file or pasted. Disk.
    func importPublicKeys(_ bytes: Data) async -> KeyImporting {
        let count: Int
        do throws(MailError) {
            guard let host else { throw .notFound }
            count = try await host.call { try $0.importOpenpgpPublicKeys(bytes: bytes).count }
        } catch {
            guard case .keyImport(let problem) = error else { return .refused(error.message) }
            return .refused(MailError.keyImportMessage(problem, .openPgp))
        }
        await loadKeyBook()
        show(Toast(icon: .key, text: String(localized: "Added \(count) keys.")))
        return .added
    }

    /// The person compared the fingerprint (or accepts a changed key): it is verified. Disk.
    func verifyKey(_ fingerprint: String) async -> Bool {
        await changeBook { try $0.verifyOpenpgpKey(fingerprint: fingerprint) }
    }

    /// Takes a key out of the book: Remove key, and Keep old key for one that changed. Disk.
    func removeBookKey(_ fingerprint: String) async -> Bool {
        await changeBook { try $0.removeOpenpgpBookKey(fingerprint: fingerprint) }
    }

    private func changeBook(_ work: @escaping @Sendable (any MailEngine) throws -> Void) async -> Bool {
        let done: Void? = await engine(report: true, work: work)
        await loadKeyBook()
        guard done != nil else { return false }
        // The open conversations with a signature: what the book says of its key changed.
        let signed = opened.filter { $0.value.withAside.messages.contains { $0.security?.signature != nil } }
        for id in signed.keys { await loadMessages(id) }
        return true
    }

    /// Add key, under a message with one attached: into the book, not verified. Network.
    func addAttachedKey(_ attachment: Attachment, account: Account.ID) async -> Bool {
        let added: [OpenPgpKey]
        do throws(MailError) {
            guard let host else { throw .notFound }
            added = try await host.call {
                try $0.addAttachedOpenpgpKey(accountId: account, messageId: attachment.messageID, attachmentId: attachment.attachmentID)
            }
        } catch {
            handle(error, account: account, report: false)
            if case .keyImport = error { alert = .failed(String(localized: "That key couldn’t be added.")) } else { alert = error }
            return false
        }
        reached(account)
        await loadKeyBook()
        guard let first = added.first else { return false }
        let address = first.addresses.first ?? ""
        show(Toast(icon: .key, text: String(localized: "Added the OpenPGP key for \(address).")))
        return true
    }
}
