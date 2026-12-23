import Foundation
import NimbraCore

/// The sample mail's keys (previews and the demo launch), as the Mac's sample data has them:
/// the work account's OpenPGP key and S/MIME certificate, the personal account without
/// either, and people's keys, one verified, one from their mail, and one that changed. No key
/// is real, and nothing is looked up anywhere: Find key finds nothing.
nonisolated struct SampleSecurity: Sendable {
    private var own: [String: OpenPgpKey] = [:]
    private var certificates: [String: SecurityCertificate] = [:]
    private var asked: [String: MessageProtection] = [:]
    private(set) var book: [KnownOpenPgpKey]

    init(accounts: [Account] = SampleData.accounts) {
        book = [
            Self.known("Daniel Osei", "daniel@example.com", Self.danielKey, .imported, .verified),
            Self.known("Jonah Reyes", "jonah@northwind.studio", Self.jonahKey, .autocrypt, .unverified),
            Self.known("Ana Petrović", "ana@northwind.studio", Self.anaKey, .wkd, .verified),
            Self.known("Ana Petrović", "ana@northwind.studio", Self.anaNewKey, .autocrypt, .changed),
        ]
        guard let work = accounts.first(where: { $0.id == SampleData.work.id }) else { return }
        own[work.id] = Self.key("Luan Gjokaj", work.email, Self.ownKey, secret: true)
        certificates[work.id] = SecurityCertificate(
            name: "Luan Gjokaj", addresses: [work.email], issuer: "Northwind Certificate Authority",
            expiresMs: 1_830_297_600_000, fingerprint: "9C:21:E4:07:B3:5A:18:6F"
        )
    }

    // MARK: An account's

    func security(of account: String) -> AccountSecurity {
        let hasKey = own[account] != nil
        let hasCertificate = certificates[account] != nil
        let scheme: SecurityScheme? = switch (hasKey, hasCertificate) {
        case (true, true): asked[account]?.scheme ?? .openPgp
        case (true, false): .openPgp
        case (false, true): .smime
        case (false, false): nil
        }
        let defaults = scheme == nil ? nil : asked[account]
        return AccountSecurity(
            hasOpenpgpKey: hasKey, hasSmimeCertificate: hasCertificate, scheme: scheme,
            protection: MessageProtection(sign: defaults?.sign == true, encrypt: defaults?.encrypt == true, scheme: scheme ?? .smime)
        )
    }

    func key(of account: String) -> OpenPgpKey? { own[account] }

    func certificate(of account: String) -> SecurityCertificate? { certificates[account] }

    mutating func makeKey(for account: Account) -> OpenPgpKey {
        let made = Self.key("Luan Gjokaj", account.email, Self.ownKey, secret: true)
        own[account.id] = made
        return made
    }

    mutating func removeKey(of account: String) { own[account] = nil }

    mutating func removeCertificate(of account: String) { certificates[account] = nil }

    mutating func ask(_ account: String, sign: Bool, encrypt: Bool) {
        guard let scheme = security(of: account).scheme else { return }
        asked[account] = MessageProtection(sign: sign, encrypt: encrypt, scheme: scheme)
    }

    mutating func choose(_ scheme: SecurityScheme, for account: String) {
        var defaults = security(of: account).protection
        defaults.scheme = scheme
        asked[account] = defaults
    }

    // MARK: People's

    func known(_ fingerprint: String) -> KnownOpenPgpKey? {
        book.first { $0.key.fingerprint == fingerprint }
    }

    /// The key a changed one took the place of.
    func before(_ fingerprint: String) -> KnownOpenPgpKey? {
        guard let changed = known(fingerprint) else { return nil }
        return book.first { other in
            other.key.fingerprint != fingerprint && other.trust != .changed
                && other.key.addresses.contains(where: changed.key.addresses.contains)
        }
    }

    mutating func verify(_ fingerprint: String) {
        let replaced = before(fingerprint)?.key.fingerprint
        book.removeAll { $0.key.fingerprint == replaced }
        guard let index = book.firstIndex(where: { $0.key.fingerprint == fingerprint }) else { return }
        book[index].trust = .verified
    }

    mutating func remove(_ fingerprint: String) {
        book.removeAll { $0.key.fingerprint == fingerprint }
    }

    /// The key Elena attached to her message, not verified.
    mutating func addAttached() -> [OpenPgpKey] {
        let added = Self.known("Elena Brooks", "elena@northwind.studio", Self.elenaKey, .attached, .unverified)
        if known(Self.elenaKey) == nil { book.append(added) }
        return [added.key]
    }

    func missing(_ addresses: [String]) -> [String] {
        addresses.filter { address in
            !book.contains { known in
                known.key.addresses.contains { $0.caseInsensitiveCompare(address) == .orderedSame }
            }
        }
    }

    /// Why a message cannot be protected as it asks.
    func problem(_ account: String, _ message: OutgoingMessage) -> ProtectionProblem? {
        guard let protection = message.protection else { return nil }
        guard security(of: account).holds(protection.scheme) else { return .noKey(scheme: protection.scheme) }
        guard protection.encrypt else { return nil }
        let recipients = [message.to, message.cc, message.bcc].flatMap { $0.split(separator: ",") }.map(Self.address)
        let missing = missing(recipients.filter { !$0.isEmpty })
        return missing.isEmpty ? nil : .missingKeys(scheme: protection.scheme, addresses: missing)
    }

    /// The address of a recipient written "Name <address>", or an address alone.
    private static func address(_ recipient: Substring) -> String {
        let inside = recipient.split(separator: "<").last ?? recipient
        return inside.prefix { $0 != ">" }.trimmingCharacters(in: .whitespaces)
    }

    // MARK: The keys

    static let jonahKey = "4E92 C7B1 06AD 3F58 E2C1 94B7 0D6F A835 1C2E 7B94"
    static let anaNewKey = "91D4 5A0C E73B 28F6 0B9E 6C17 A25F D380 47E1 9B2C"
    private static let ownKey = "7B1E 94C2 0D5A 3F86 E417 2C9B 51A0 D8E3 6F42 9C1D"
    private static let danielKey = "A3F0 2E71 9BC4 58D6 1E0F 7A2C 4D93 B6E1 08C5 F27A"
    private static let anaKey = "D17C 0B4E 92F3 6A85 C1D2 E038 5C8E 1F27 A94D 03B6"
    private static let elenaKey = "2F8B D640 73CE 915A E80D 3B72 C49F 06A1 5DE7 B813"

    /// What Attach my public key attaches and Export public key writes: not a real key.
    static let publicKey = "-----BEGIN PGP PUBLIC KEY BLOCK-----\nComment: Nimbra sample mail, not a real key\n\n-----END PGP PUBLIC KEY BLOCK-----\n"

    private static func key(_ name: String, _ address: String, _ fingerprint: String, secret: Bool = false) -> OpenPgpKey {
        OpenPgpKey(
            fingerprint: fingerprint, userIds: ["\(name) <\(address)>"], addresses: [address], createdMs: 1_764_547_200_000,
            expiresMs: 1_859_241_600_000, algorithm: "Ed25519", canSign: true, canEncrypt: true, hasSecret: secret
        )
    }

    private static func known(
        _ name: String, _ address: String, _ fingerprint: String, _ origin: OpenPgpKeyOrigin, _ trust: OpenPgpKeyTrust
    ) -> KnownOpenPgpKey {
        KnownOpenPgpKey(
            key: key(name, address, fingerprint), origin: origin, trust: trust,
            firstSeenMs: 1_764_547_200_000, lastSeenMs: 1_766_361_600_000
        )
    }

    // MARK: The mail

    /// Jonah's Component audit: signed by a key nobody compared, and encrypted.
    static let jonahs = MessageSecurity(
        scheme: .openPgp,
        signature: MessageSignature(verdict: .untrusted, signer: SecurityCertificate(
            name: "Jonah Reyes", addresses: ["jonah@northwind.studio"], issuer: "", expiresMs: 1_859_241_600_000, fingerprint: jonahKey
        )),
        encryption: .decrypted, signerKeyChanged: false
    )

    /// Mira's launch plan: signed with a certificate this iPhone trusts.
    static let miras = MessageSecurity(
        scheme: .smime,
        signature: MessageSignature(verdict: .trusted, signer: SecurityCertificate(
            name: "Mira Kovač", addresses: ["mira@northwind.studio"], issuer: "Northwind Certificate Authority",
            expiresMs: 1_830_297_600_000, fingerprint: "3A:7F:0C:91:5E:D2:44:B8"
        )),
        encryption: .none, signerKeyChanged: false
    )
}
