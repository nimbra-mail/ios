import Foundation

/// What a person chooses in Settings that this iPhone keeps itself (`@AppStorage` and the
/// notification store), not the engine: it goes in the settings backup under `app.ios`, so
/// a backup brings it back. Each value is read from and written to the same defaults the
/// screens use, under their own keys, so a change shows at once.
///
/// In the file each one has a stable name and its value as kept (an enum's raw value, a
/// number, a switch). Reading a file, a value that is missing, of the wrong type or not one
/// this version knows leaves the current one as it is.
///
/// Left out on purpose, as they are not settings: the labels folded in Mailboxes
/// (`LabelFolds`), where the inbox was left (`PlaceStore`), the first sync and the push
/// registration (`FirstSyncStore`, `PushStore`, `NotificationLedger`), what notifications
/// already asked or showed (`NotificationStore`'s asked flag, cursors, scheduled returns
/// and waiting notes), whether the bar's round button still shows how to hold it (`Bar.Held`,
/// `Bar.HoldHints`) and the day of the last open (`UsageCounts.lastOpenedKey`). Apple
/// Contacts (`SystemContacts.isOnKey`) stays out too: turning it on reads this iPhone's
/// address book, which only the person may allow here, with iOS's own question. Gatekeeper is
/// the engine's, and stays out of its part of the file: each device has its own, with its
/// own answers.
nonisolated struct DevicePreferences: Equatable, Sendable {
    var appearance: Appearance
    var themeColors: ThemeColors
    var inboxType: InboxType
    var accountNames: Bool
    var inboxZero: InboxZeroLook
    var spaceButtonSide: SpaceButtonSide
    var swipes: Swipes
    var afterHandling: AfterHandling
    var usageCounts: Bool
    /// The snooze time last picked, in minutes after midnight.
    var snoozeTime: Int
    var snoozeOnlyIfNoReply: Bool
    var notificationButtons: [NotificationButton]
    var notificationSound: NotificationSoundOption

    /// Its name under the backup's `app`.
    static let appKey = "ios"

    /// The file's names for them. Never change one: files already made use it.
    enum Key {
        static let appearance = "appearance"
        static let themeColors = "themeColors"
        static let inboxType = "inboxType"
        static let accountNames = "accountNames"
        static let inboxZero = "inboxZero"
        static let spaceButtonSide = "spaceButtonSide"
        static let swipes = "swipes"
        static let swipeRight = "right"
        static let swipeLeft = "left"
        static let swipeLeftFull = "leftFull"
        static let afterHandling = "afterHandling"
        static let usageCounts = "usageCounts"
        static let snoozeTime = "snoozeTime"
        static let snoozeOnlyIfNoReply = "snoozeOnlyIfNoReply"
        static let notificationButtons = "notificationButtons"
        static let notificationSound = "notificationSound"
        /// Whether each account notifies, by its address: account ids are made on each
        /// device, so another iPhone knows the same account by another id. The engine keeps
        /// these switches and its part of the file has them too; written here for the
        /// versions that kept them on the iPhone.
        static let accountNotifications = "accountNotifications"
    }

    /// As kept in `defaults`, with each screen's default where nothing is kept.
    init(defaults: UserDefaults) {
        let notifications = NotificationStore(defaults: defaults)
        appearance = defaults.string(forKey: Appearance.key).flatMap(Appearance.init(rawValue:)) ?? .system
        themeColors = defaults.string(forKey: ThemeColors.key).flatMap(ThemeColors.init(rawValue:)) ?? .nimbra
        inboxType = defaults.string(forKey: InboxType.key).flatMap(InboxType.init(rawValue:)) ?? .standard
        accountNames = defaults.object(forKey: ListLook.accountNamesKey) as? Bool ?? ListLook.accountNamesByDefault
        inboxZero = defaults.string(forKey: InboxZeroLook.key).flatMap(InboxZeroLook.init(rawValue:)) ?? InboxZeroLook.byDefault
        spaceButtonSide = defaults.string(forKey: SpaceButtonSide.key).flatMap(SpaceButtonSide.init(rawValue:)) ?? SpaceButtonSide.byDefault
        swipes = Swipes(defaults: defaults)
        afterHandling = defaults.string(forKey: AfterHandling.key).flatMap(AfterHandling.init(rawValue:)) ?? AfterHandling.byDefault
        usageCounts = defaults.object(forKey: UsageCounts.onKey) as? Bool ?? true
        snoozeTime = defaults.object(forKey: SnoozeDefaults.timeKey) as? Int ?? SnoozeDefaults.timeByDefault
        snoozeOnlyIfNoReply = defaults.object(forKey: SnoozeDefaults.onlyIfNoReplyKey) as? Bool ?? SnoozeDefaults.onlyIfNoReplyByDefault
        notificationButtons = notifications.buttons
        notificationSound = NotificationSoundOption.from(savedName: notifications.soundName)
    }

    /// Writes every one back, under the keys the screens read.
    func save(to defaults: UserDefaults) {
        defaults.set(appearance.rawValue, forKey: Appearance.key)
        defaults.set(themeColors.rawValue, forKey: ThemeColors.key)
        defaults.set(inboxType.rawValue, forKey: InboxType.key)
        defaults.set(accountNames, forKey: ListLook.accountNamesKey)
        defaults.set(inboxZero.rawValue, forKey: InboxZeroLook.key)
        defaults.set(spaceButtonSide.rawValue, forKey: SpaceButtonSide.key)
        swipes.save(to: defaults)
        defaults.set(afterHandling.rawValue, forKey: AfterHandling.key)
        defaults.set(usageCounts, forKey: UsageCounts.onKey)
        defaults.set(snoozeTime, forKey: SnoozeDefaults.timeKey)
        defaults.set(snoozeOnlyIfNoReply, forKey: SnoozeDefaults.onlyIfNoReplyKey)
        let notifications = NotificationStore(defaults: defaults)
        notifications.buttons = notificationButtons
        notifications.soundName = notificationSound.rawValue
    }

    // MARK: In the backup

    /// The object for `app.ios`: JSON values only. `accounts` give the addresses the
    /// per-account switches are kept under.
    func dictionary(accounts: [Account]) -> [String: Any] {
        var notifies: [String: Any] = [:]
        for account in accounts {
            notifies[account.email.lowercased()] = !account.isMuted
        }
        return [
            Key.appearance: appearance.rawValue,
            Key.themeColors: themeColors.rawValue,
            Key.inboxType: inboxType.rawValue,
            Key.accountNames: accountNames,
            Key.inboxZero: inboxZero.rawValue,
            Key.spaceButtonSide: spaceButtonSide.rawValue,
            Key.swipes: [
                Key.swipeRight: swipes.right.rawValue,
                Key.swipeLeft: swipes.left.rawValue,
                Key.swipeLeftFull: swipes.leftFull.rawValue,
            ],
            Key.afterHandling: afterHandling.rawValue,
            Key.usageCounts: usageCounts,
            Key.snoozeTime: snoozeTime,
            Key.snoozeOnlyIfNoReply: snoozeOnlyIfNoReply,
            Key.notificationButtons: notificationButtons.map(\.rawValue),
            Key.notificationSound: notificationSound.rawValue,
            Key.accountNotifications: notifies,
        ]
    }

    /// These preferences with each valid value of `object` (an `app.ios` from a file, as
    /// `JSONSerialization` reads it) in place of the current one. A value that is missing,
    /// of the wrong type or unknown keeps the current one.
    func applying(_ object: [String: Any]) -> DevicePreferences {
        var out = self
        if let value = Self.choice(object[Key.appearance], Appearance.self) { out.appearance = value }
        if let value = Self.choice(object[Key.themeColors], ThemeColors.self) { out.themeColors = value }
        if let value = Self.choice(object[Key.inboxType], InboxType.self) { out.inboxType = value }
        if let value = Self.bool(object[Key.accountNames]) { out.accountNames = value }
        if let value = Self.choice(object[Key.inboxZero], InboxZeroLook.self) { out.inboxZero = value }
        if let value = Self.choice(object[Key.spaceButtonSide], SpaceButtonSide.self) { out.spaceButtonSide = value }
        if let swipes = object[Key.swipes] as? [String: Any] {
            if let value = Self.choice(swipes[Key.swipeRight], SwipeChoice.self) { out.swipes.right = value }
            if let value = Self.choice(swipes[Key.swipeLeft], SwipeChoice.self) { out.swipes.left = value }
            if let value = Self.choice(swipes[Key.swipeLeftFull], SwipeChoice.self) { out.swipes.leftFull = value }
        }
        if let value = Self.choice(object[Key.afterHandling], AfterHandling.self) { out.afterHandling = value }
        if let value = Self.bool(object[Key.usageCounts]) { out.usageCounts = value }
        if let value = Self.integer(object[Key.snoozeTime]), (0 ..< 24 * 60).contains(value) { out.snoozeTime = value }
        if let value = Self.bool(object[Key.snoozeOnlyIfNoReply]) { out.snoozeOnlyIfNoReply = value }
        // All of them or none: a list with one unknown name is not this version's to read.
        if let names = object[Key.notificationButtons] as? [Any] {
            let buttons = names.compactMap { Self.choice($0, NotificationButton.self) }
            let kept = Set(buttons)
            if buttons.count == names.count { out.notificationButtons = NotificationButton.allCases.filter(kept.contains) }
        }
        if let value = Self.choice(object[Key.notificationSound], NotificationSoundOption.self) { out.notificationSound = value }
        return out
    }

    /// Whether each of `accounts` the file names notifies, by id, from a file made while the
    /// switches were kept on the iPhone. An account whose switch is in the engine's part of
    /// the file is left out: the engine has imported it, and this one may be older.
    static func accountNotifications(inBackup bytes: Data, accounts: [Account]) -> [Account.ID: Bool] {
        guard let notifies = object(inBackup: bytes)?[Key.accountNotifications] as? [String: Any] else { return [:] }
        let file = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any]
        let engines = (file?["accounts"] as? [[String: Any]] ?? [])
            .filter { bool($0["notifications_muted"]) != nil }
            .compactMap { ($0["email"] as? String)?.lowercased() }
        var byAddress: [String: Bool] = [:]
        for (address, value) in notifies {
            if let on = bool(value) { byAddress[address.lowercased()] = on }
        }
        for address in engines { byAddress[address] = nil }
        return Dictionary(uniqueKeysWithValues: accounts.compactMap { account in
            byAddress[account.email.lowercased()].map { (account.id, $0) }
        })
    }

    /// The `app.ios` object in a backup file's bytes, or nil when it has none (a Mac's or an
    /// Android phone's file) or is not a JSON object.
    static func object(inBackup bytes: Data) -> [String: Any]? {
        guard let file = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let app = file["app"] as? [String: Any] else { return nil }
        return app[appKey] as? [String: Any]
    }

    /// The engine's backup with these preferences as `app.ios`, beside what else `app` holds,
    /// pretty-printed as the engine writes it. Bytes that are not a JSON object come back
    /// as they are.
    func adding(to bytes: Data, accounts: [Account]) throws -> Data {
        guard var file = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any] else { return bytes }
        var app = file["app"] as? [String: Any] ?? [:]
        app[Self.appKey] = dictionary(accounts: accounts)
        file["app"] = app
        return try JSONSerialization.data(withJSONObject: file, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    }

    // MARK: Checked values

    /// A string naming one of `type`'s cases.
    private static func choice<T: RawRepresentable>(_ value: Any?, _ type: T.Type) -> T? where T.RawValue == String {
        (value as? String).flatMap(T.init(rawValue:))
    }

    /// A JSON `true` or `false`, never a number.
    private static func bool(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber, isBoolean(number) else { return nil }
        return number.boolValue
    }

    /// A whole JSON number, never `true` or `false`.
    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, !isBoolean(number) else { return nil }
        let double = number.doubleValue
        guard double.isFinite, double.rounded() == double, abs(double) <= Double(Int32.max) else { return nil }
        return Int(double)
    }

    /// `JSONSerialization` reads `true` and `false` as numbers too: CoreFoundation's boolean
    /// type tells them apart.
    private static func isBoolean(_ number: NSNumber) -> Bool {
        CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}
