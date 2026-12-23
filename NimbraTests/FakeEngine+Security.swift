import Foundation
import NimbraCore
import Synchronization
@testable import Nimbra

/// Keys, certificates and protection, in memory: no real key, Keychain or key server.
nonisolated extension FakeEngine {
    // MARK: An account's

    func accountSecurity(accountId: String) throws -> AccountSecurity {
        try failing("accountSecurity")
        return state.withLock { $0.securities[accountId] ?? SecurityFixture.nothing }
    }

    func setDefaultProtection(accountId: String, sign: Bool, encrypt: Bool) throws {
        try record("setDefaultProtection \(accountId)", "setDefaultProtection")
        state.withLock { state in
            var security = state.securities[accountId] ?? SecurityFixture.nothing
            security.protection.sign = sign
            security.protection.encrypt = encrypt
            state.securities[accountId] = security
        }
    }

    func chooseSecurityScheme(accountId: String, scheme: SecurityScheme) throws {
        try record("chooseScheme \(accountId)", "chooseScheme")
        state.withLock { state in
            state.securities[accountId]?.scheme = scheme
            state.securities[accountId]?.protection.scheme = scheme
        }
    }

    func protectionProblem(accountId: String, message: OutgoingMessage) throws -> ProtectionProblem? {
        try record("protectionProblem \(accountId)", "protectionProblem")
        return state.withLock { $0.problem }(message)
    }

    func openpgpKey(accountId: String) throws -> OpenPgpKey? {
        try failing("openpgpKey")
        return state.withLock { $0.ownKeys[accountId] }
    }

    func generateOpenpgpKey(accountId: String) throws -> OpenPgpKey {
        try record("generateKey \(accountId)", "generateKey")
        let key = SecurityFixture.key("made")
        state.withLock { $0.ownKeys[accountId] = key }
        return key
    }

    /// Never says the passphrase, only whether there was one.
    func importOpenpgpKey(accountId: String, bytes: Data, passphrase: String?) throws -> OpenPgpKey {
        try record("importKey \(accountId) \(passphrase == nil ? "locked" : "unlocked")", "importKey")
        let key = SecurityFixture.key("imported")
        state.withLock { $0.ownKeys[accountId] = key }
        return key
    }

    func exportOpenpgpPublicKey(accountId: String) throws -> String? {
        state.withLock { $0.ownKeys[accountId] }.map { _ in "public \(accountId)" }
    }

    func exportOpenpgpBackup(accountId: String, passphrase: String?) throws -> String? {
        try record("backup \(accountId) \(passphrase == nil ? "open" : "locked")", "backup")
        return state.withLock { $0.ownKeys[accountId] }.map { _ in "secret \(accountId)" }
    }

    func removeOpenpgpKey(accountId: String) throws {
        try record("removeKey \(accountId)", "removeKey")
        state.withLock { $0.ownKeys[accountId] = nil }
    }

    func refreshOpenpgpKey(accountId: String) {}

    func openpgpPublicKeyFile(accountId: String) throws -> OutgoingFile? {
        state.withLock { $0.ownKeys[accountId] }.map {
            OutgoingFile(name: "OpenPGP_\($0.fingerprint).asc", mime: "application/pgp-keys", bytes: Data(accountId.utf8))
        }
    }

    func smimeCertificate(accountId: String) throws -> SecurityCertificate? {
        state.withLock { $0.certificates[accountId] }
    }

    func importSmimeCertificate(accountId: String, p12: Data, password: String) throws -> SecurityCertificate {
        try record("importCertificate \(accountId)", "importCertificate")
        state.withLock { $0.certificates[accountId] = SecurityFixture.certificate }
        return SecurityFixture.certificate
    }

    func removeSmimeCertificate(accountId: String) throws {
        try record("removeCertificate \(accountId)", "removeCertificate")
        state.withLock { $0.certificates[accountId] = nil }
    }

    // MARK: People's

    func openpgpBook() -> [KnownOpenPgpKey] { state.withLock { $0.book } }

    func openpgpKnownKey(fingerprint: String) -> KnownOpenPgpKey? {
        openpgpBook().first { $0.key.fingerprint == fingerprint }
    }

    func openpgpKeyBefore(fingerprint: String) -> KnownOpenPgpKey? {
        openpgpBook().first { $0.key.fingerprint != fingerprint && $0.trust != .changed }
    }

    func importOpenpgpPublicKeys(bytes: Data) throws -> [OpenPgpKey] {
        try record("importPublicKeys \(bytes.count)", "importPublicKeys")
        let added = SecurityFixture.known("added", .verified)
        state.withLock { $0.book.append(added) }
        return [added.key]
    }

    func addAttachedOpenpgpKey(accountId: String, messageId: String, attachmentId: String) throws -> [OpenPgpKey] {
        try record("addAttachedKey \(messageId) \(attachmentId)", "addAttachedKey")
        return [SecurityFixture.key("attached")]
    }

    func verifyOpenpgpKey(fingerprint: String) throws {
        try record("verifyKey \(fingerprint)", "verifyKey")
        state.withLock { state in
            guard let index = state.book.firstIndex(where: { $0.key.fingerprint == fingerprint }) else { return }
            state.book[index].trust = .verified
        }
    }

    func removeOpenpgpBookKey(fingerprint: String) throws {
        try record("removeBookKey \(fingerprint)", "removeBookKey")
        state.withLock { $0.book.removeAll { $0.key.fingerprint == fingerprint } }
    }

    func missingOpenpgpKeys(addresses: [String]) -> [String] {
        state.withLock { state in addresses.filter(state.keyless.contains) }
    }

    func discoverOpenpgpKey(accountId: String, address: String) throws -> OpenPgpKey? {
        try record("discover \(address)", "discover")
        return state.withLock { state in
            guard state.onDomain.contains(address) else { return nil }
            state.keyless.remove(address)
            return SecurityFixture.key(address)
        }
    }

    func searchOpenpgpKeyserver(address: String) throws -> OpenPgpKey? {
        try record("keyserver \(address)", "keyserver")
        return state.withLock { state in
            guard state.onServer.contains(address) else { return nil }
            state.keyless.remove(address)
            return SecurityFixture.key(address)
        }
    }
}

nonisolated enum SecurityFixture {
    static let nothing = AccountSecurity(
        hasOpenpgpKey: false, hasSmimeCertificate: false, scheme: nil,
        protection: MessageProtection(sign: false, encrypt: false, scheme: .smime)
    )

    static func openpgp(sign: Bool = false, encrypt: Bool = false) -> AccountSecurity {
        AccountSecurity(
            hasOpenpgpKey: true, hasSmimeCertificate: false, scheme: .openPgp,
            protection: MessageProtection(sign: sign, encrypt: encrypt, scheme: .openPgp)
        )
    }

    static func smime(sign: Bool = false, encrypt: Bool = false) -> AccountSecurity {
        AccountSecurity(
            hasOpenpgpKey: false, hasSmimeCertificate: true, scheme: .smime,
            protection: MessageProtection(sign: sign, encrypt: encrypt, scheme: .smime)
        )
    }

    static func key(_ fingerprint: String, address: String = "ben@example.com") -> OpenPgpKey {
        OpenPgpKey(
            fingerprint: fingerprint, userIds: ["Ben <\(address)>"], addresses: [address], createdMs: 1_764_547_200_000,
            expiresMs: nil, algorithm: "Ed25519", canSign: true, canEncrypt: true, hasSecret: false
        )
    }

    static func known(_ fingerprint: String, _ trust: OpenPgpKeyTrust) -> KnownOpenPgpKey {
        KnownOpenPgpKey(key: key(fingerprint), origin: .imported, trust: trust, firstSeenMs: 0, lastSeenMs: 0)
    }

    static let certificate = SecurityCertificate(
        name: "Ben", addresses: ["ben@example.com"], issuer: "Authority", expiresMs: 1_900_000_000_000, fingerprint: "AA:BB"
    )

    /// The least that is shaped like a `.p12`: version 3 and an empty SEQUENCE.
    static let p12 = Data([0x30, 0x06, 0x02, 0x01, 0x03, 0x30, 0x01, 0x00])

    static func security(
        _ verdict: SignatureVerdict?, _ encryption: EncryptionState = .none, scheme: SecurityScheme = .openPgp,
        changed: Bool = false, signer: SecurityCertificate? = certificate
    ) -> MessageSecurity {
        MessageSecurity(
            scheme: scheme, signature: verdict.map { MessageSignature(verdict: $0, signer: signer) },
            encryption: encryption, signerKeyChanged: changed
        )
    }

    static func message(
        _ id: String = "<m1@example.com>", security: MessageSecurity? = nil, protectedSubject: String? = nil,
        attachments: [AttachmentInfo] = []
    ) -> MailMessage {
        MailMessage(
            key: "", from: NimbraCore.Person(name: "Ana Lima", address: "ana@example.com"), to: [], cc: [], bcc: [], replyTo: nil,
            sender: "Ana Lima", address: "ana@example.com", others: [], messageId: id, timestampMs: 1_800_000_000_000,
            snippet: "The number is 9", blocks: [], text: "The number is 9", html: "<p>The number is 9</p>", attachments: attachments,
            unsubscribe: nil, authenticity: .unknown, ownCopy: false, security: security, protectedSubject: protectedSubject
        )
    }
}
