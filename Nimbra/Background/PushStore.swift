import Foundation
import NimbraCore
import Security
import Synchronization

/// Push's settings for this build: Nimbra's push server, and Gmail's Pub/Sub topic from
/// Info.plist's `NimbraGmailTopic` (`Config/Push.xcconfig`, not a secret). Without a topic
/// Gmail accounts are not pushed and stay on the background refresh.
nonisolated enum PushConfig {
    static let serverURL = "https://push.nimbra.me"
    /// Gmail tells every inbox change (reads and archives too): until Apple grants the
    /// notification filtering entitlement, a Gmail push only wakes the app to check.
    static let gmailMode: GmailPushMode = .background
    /// The device is registered again at least this often (the server allows 30
    /// registrations a day per device, accounts included).
    static let deviceInterval: TimeInterval = 24 * 3600
    /// An account's push is renewed once less than this is left of it (Gmail's watch and
    /// Graph's subscription last about a week).
    static let renewWindow: TimeInterval = 3 * 24 * 3600

    static let bundledGmailTopic: String? = {
        guard let topic = Bundle.main.object(forInfoDictionaryKey: "NimbraGmailTopic") as? String,
              topic.hasPrefix("projects/"), topic.hasSuffix("/topics/gmail-push") else { return nil }
        return topic
    }()
}

/// What the app keeps about push: the device's id and secret (made once, in the Keychain),
/// its last registration at the server (the APNs token, environment, mode and when), and
/// each account's opaque hint and registration. No mail, and the hint is random, never the
/// address.
nonisolated final class PushStore: @unchecked Sendable {
    // UserDefaults and the Keychain are thread-safe; they are the only state.
    private let defaults: UserDefaults
    let secrets: any SharedSecrets

    init(defaults: UserDefaults = .standard, secrets: any SharedSecrets = KeychainItems()) {
        self.defaults = defaults
        self.secrets = secrets
    }

    private enum Key {
        static let deviceID = "device-id"
        static let deviceSecret = "device-secret"
        static let device = "Push.Device"
        static func account(_ id: String) -> String { "Push.Account.\(id)" }
    }

    // MARK: The device

    /// This device at the push server: its id (a UUID v4) and secret (32 random bytes,
    /// base64url), made the first time and kept in the Keychain. Nil when the Keychain
    /// cannot keep them.
    func server() -> PushServer? {
        if let id = secrets.data(Key.deviceID).flatMap({ String(data: $0, encoding: .utf8) }),
           let secret = secrets.data(Key.deviceSecret).flatMap({ String(data: $0, encoding: .utf8) }) {
            return PushServer(url: PushConfig.serverURL, deviceId: id, deviceSecret: secret)
        }
        guard let secret = Self.random(bytes: 32) else { return nil }
        let id = UUID().uuidString.lowercased()
        guard secrets.set(Data(secret.utf8), for: Key.deviceSecret),
              secrets.set(Data(id.utf8), for: Key.deviceID) else { return nil }
        device = nil
        return PushServer(url: PushConfig.serverURL, deviceId: id, deviceSecret: secret)
    }

    /// The server refused the device's key: a new id and secret are made at the next
    /// `server()`, and the device is registered again.
    func resetDevice() {
        secrets.set(nil, for: Key.deviceID)
        secrets.set(nil, for: Key.deviceSecret)
        device = nil
    }

    /// The device's last registration at the server.
    nonisolated struct DeviceRecord: Codable, Equatable, Sendable {
        let token: String
        let environment: String
        let gmailMode: String
        let at: Date

        init(token: String, environment: PushEnvironment, gmailMode: GmailPushMode, at: Date) {
            self.token = token
            self.environment = environment == .production ? "production" : "sandbox"
            self.gmailMode = gmailMode == .alert ? "alert" : "background"
            self.at = at
        }

        /// Registering again is needed when the token, the environment or the mode changed,
        /// or a day has passed.
        func isCurrent(token: String, environment: PushEnvironment, gmailMode: GmailPushMode, now: Date) -> Bool {
            let same = DeviceRecord(token: token, environment: environment, gmailMode: gmailMode, at: at)
            return same == self && now.timeIntervalSince(at) < PushConfig.deviceInterval && now >= at
        }
    }

    var device: DeviceRecord? {
        get { decoded(Key.device) }
        set { encode(newValue, Key.device) }
    }

    // MARK: Accounts

    /// An account's push as kept: its hint, and its registration while it is pushed.
    nonisolated struct AccountPush: Codable, Equatable, Sendable {
        let hint: String
        var registration: Registration?
    }

    /// `PushRegistration`, as kept. One kept before every folder could be pushed reads as
    /// the inbox's alone (`allFolders` false, no second subscription).
    nonisolated struct Registration: Codable, Equatable, Sendable {
        let graph: Bool
        let expiresAtMs: Int64
        let cursor: String?
        let subscriptionID: String?
        /// Every folder is pushed now, not only the inbox.
        let allFolders: Bool
        /// Microsoft's second subscription, to the whole mailbox, while every folder is pushed.
        let foldersSubscriptionID: String?

        init(_ registration: PushRegistration) {
            graph = registration.provider == .graph
            expiresAtMs = registration.expiresAtMs
            cursor = registration.cursor
            subscriptionID = registration.subscriptionId
            allFolders = registration.allFolders
            foldersSubscriptionID = registration.foldersSubscriptionId
        }

        private enum CodingKeys: String, CodingKey {
            case graph, expiresAtMs, cursor, subscriptionID, allFolders, foldersSubscriptionID
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            graph = try container.decode(Bool.self, forKey: .graph)
            expiresAtMs = try container.decode(Int64.self, forKey: .expiresAtMs)
            cursor = try container.decodeIfPresent(String.self, forKey: .cursor)
            subscriptionID = try container.decodeIfPresent(String.self, forKey: .subscriptionID)
            allFolders = try container.decodeIfPresent(Bool.self, forKey: .allFolders) ?? false
            foldersSubscriptionID = try container.decodeIfPresent(String.self, forKey: .foldersSubscriptionID)
        }

        var engine: PushRegistration {
            PushRegistration(
                provider: graph ? .graph : .gmail, expiresAtMs: expiresAtMs, cursor: cursor, subscriptionId: subscriptionID,
                allFolders: allFolders, foldersSubscriptionId: foldersSubscriptionID
            )
        }

        var expires: Date { Date(milliseconds: expiresAtMs) }

        /// Renew it: less than the renew window is left.
        func isDue(now: Date) -> Bool {
            expires.timeIntervalSince(now) < PushConfig.renewWindow
        }
    }

    func account(_ id: String) -> AccountPush? {
        decoded(Key.account(id))
    }

    func setAccount(_ push: AccountPush?, for id: String) {
        encode(push, Key.account(id))
    }

    /// The account's hint: random (16 bytes, base64url: never an `@`, never the address),
    /// made the first time and kept.
    func hint(for id: String) -> String {
        if let kept = account(id) { return kept.hint }
        let hint = Self.random(bytes: 16) ?? UUID().uuidString.lowercased()
        setAccount(AccountPush(hint: hint), for: id)
        return hint
    }

    /// The account a push's hint names, of those listed.
    func account(hint: String, among ids: [String]) -> String? {
        ids.first { account($0)?.hint == hint }
    }

    /// An account removed from the device: nothing of its push stays.
    func forget(_ id: String) {
        setAccount(nil, for: id)
    }

    // MARK: Helpers

    /// `bytes` random bytes in base64url, without padding.
    static func random(bytes count: Int) -> String? {
        var bytes = [UInt8](repeating: 0, count: count)
        guard SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess else { return nil }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func decoded<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T?, _ key: String) {
        defaults.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

/// `SharedSecrets` in memory: the demo and the tests, never the Keychain.
nonisolated final class MemorySecrets: SharedSecrets {
    private let items = Mutex<[String: Data]>([:])

    func data(_ name: String) -> Data? {
        items.withLock { $0[name] }
    }

    @discardableResult
    func set(_ data: Data?, for name: String) -> Bool {
        items.withLock { $0[name] = data }
        return true
    }
}
