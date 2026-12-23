import Foundation
import NimbraCore
import Synchronization

/// The sample's keys and certificates (`SampleSecurity`), in memory: none is real, and no file
/// can be imported.
nonisolated extension SampleEngine {
    private func owner(_ accountId: String) throws -> Account {
        guard let account = accounts().first(where: { $0.id == accountId }) else { throw NimbraError.NotFound }
        return Account(account)
    }

    // MARK: An account's

    func accountSecurity(accountId: String) throws -> AccountSecurity {
        keys.withLock { $0.security(of: accountId) }
    }

    func setDefaultProtection(accountId: String, sign: Bool, encrypt: Bool) throws {
        keys.withLock { $0.ask(accountId, sign: sign, encrypt: encrypt) }
    }

    func chooseSecurityScheme(accountId: String, scheme: SecurityScheme) throws {
        keys.withLock { $0.choose(scheme, for: accountId) }
    }

    func protectionProblem(accountId: String, message: OutgoingMessage) throws -> ProtectionProblem? {
        keys.withLock { $0.problem(accountId, message) }
    }

    func openpgpKey(accountId: String) throws -> OpenPgpKey? {
        keys.withLock { $0.key(of: accountId) }
    }

    func generateOpenpgpKey(accountId: String) throws -> OpenPgpKey {
        let account = try owner(accountId)
        return keys.withLock { $0.makeKey(for: account) }
    }

    func importOpenpgpKey(accountId: String, bytes: Data, passphrase: String?) throws -> OpenPgpKey {
        throw NimbraError.KeyImport(problem: .unreadable)
    }

    func exportOpenpgpPublicKey(accountId: String) throws -> String? {
        try openpgpKey(accountId: accountId).map { _ in SampleSecurity.publicKey }
    }

    func exportOpenpgpBackup(accountId: String, passphrase: String?) throws -> String? {
        try exportOpenpgpPublicKey(accountId: accountId)
    }

    func removeOpenpgpKey(accountId: String) throws {
        keys.withLock { $0.removeKey(of: accountId) }
    }

    func refreshOpenpgpKey(accountId: String) {}

    func openpgpPublicKeyFile(accountId: String) throws -> OutgoingFile? {
        try openpgpKey(accountId: accountId).map { key in
            OutgoingFile(
                name: KeyFile.name(key.fingerprint, backup: false), mime: "application/pgp-keys", bytes: Data(SampleSecurity.publicKey.utf8)
            )
        }
    }

    func smimeCertificate(accountId: String) throws -> SecurityCertificate? {
        keys.withLock { $0.certificate(of: accountId) }
    }

    func importSmimeCertificate(accountId: String, p12: Data, password: String) throws -> SecurityCertificate {
        throw NimbraError.KeyImport(problem: .unreadable)
    }

    func removeSmimeCertificate(accountId: String) throws {
        keys.withLock { $0.removeCertificate(of: accountId) }
    }

    // MARK: People's

    func openpgpBook() -> [KnownOpenPgpKey] { keys.withLock { $0.book } }

    func openpgpKnownKey(fingerprint: String) -> KnownOpenPgpKey? { keys.withLock { $0.known(fingerprint) } }

    func openpgpKeyBefore(fingerprint: String) -> KnownOpenPgpKey? { keys.withLock { $0.before(fingerprint) } }

    func importOpenpgpPublicKeys(bytes: Data) throws -> [OpenPgpKey] {
        throw NimbraError.KeyImport(problem: .unreadable)
    }

    func addAttachedOpenpgpKey(accountId: String, messageId: String, attachmentId: String) throws -> [OpenPgpKey] {
        keys.withLock { $0.addAttached() }
    }

    func verifyOpenpgpKey(fingerprint: String) throws { keys.withLock { $0.verify(fingerprint) } }

    func removeOpenpgpBookKey(fingerprint: String) throws { keys.withLock { $0.remove(fingerprint) } }

    func missingOpenpgpKeys(addresses: [String]) -> [String] { keys.withLock { $0.missing(addresses) } }

    func discoverOpenpgpKey(accountId: String, address: String) throws -> OpenPgpKey? { nil }

    func searchOpenpgpKeyserver(address: String) throws -> OpenPgpKey? { nil }
}
