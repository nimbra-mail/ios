import Foundation
import NimbraCore

/// What the Notification Service Extension needs to know about the accounts pushed to this
/// device, written by the app whenever it changes: which account a push's `hint` names,
/// its address, its blocked senders, whether its switch is on, and the notification
/// preferences, and where senders' pictures come from. Kept in the shared Keychain (addresses are personal), never in a file;
/// the extension opens no engine and no store of the app's.
nonisolated struct PushSnapshot: Codable, Equatable, Sendable {
    nonisolated struct Account: Codable, Equatable, Sendable {
        let accountID: String
        let address: String
        var blocked: [String] = []
        /// The account's switch in Settings is off.
        var muted = false
    }

    /// By hint.
    var accounts: [String: Account] = [:]
    /// Notifications are on in Preferences and allowed by iOS.
    var notifications = false
    /// Nimbra's mail sound (Preferences).
    var sound = true
    /// The notification sound file or option chosen in Settings.
    var soundName: String?
    /// The sources of senders' pictures that are on, in the user's order (Settings ›
    /// Appearance › Profile Pictures), by id: what `PushPictures` may read for a push's
    /// notification. Nil in a snapshot written before: no pictures.
    var pictureSources: [String]?

    /// `pictureSources` as the engine names them; ids it does not know are left out.
    var pictureSourceIDs: [AvatarSourceId] {
        (pictureSources ?? []).compactMap(AvatarSourceId.init(snapshotID:))
    }

    private static let item = "snapshot"

    static func load(from secrets: any SharedSecrets) -> PushSnapshot? {
        secrets.data(item).flatMap { try? JSONDecoder().decode(PushSnapshot.self, from: $0) }
    }

    @discardableResult
    func save(to secrets: any SharedSecrets) -> Bool {
        guard let data = try? JSONEncoder().encode(self) else { return false }
        return secrets.set(data, for: Self.item)
    }
}

nonisolated extension AvatarSourceId {
    /// How `PushSnapshot` writes it.
    var snapshotID: String {
        switch self {
        case .apple: "apple"
        case .business: "business"
        case .gravatar: "gravatar"
        case .website: "website"
        case .google: "google"
        }
    }

    init?(snapshotID: String) {
        guard let id = [AvatarSourceId.apple, .business, .gravatar, .website, .google].first(where: { $0.snapshotID == snapshotID }) else { return nil }
        self = id
    }
}
