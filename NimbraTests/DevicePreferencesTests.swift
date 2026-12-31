import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// The settings this iPhone keeps itself (`DevicePreferences`) in the settings backup's
/// `app.ios`: exported beside the engine's, brought back on import, each value checked.
/// Every setting kept outside the engine's Settings has a line here.
@MainActor
struct DevicePreferencesTests {
    private static let accounts = [Fixture.gmail, Fixture.microsoft]
    private static let review = BackupReview(accounts: ["ana@gmail.com", "ana@outlook.com"], added: [], missing: [])

    private func app(backup: String = #"{"nimbra":"settings"}"#) async -> AppModel {
        let engine = FakeEngine(accounts: Self.accounts)
        engine.state.withLock {
            $0.backup = Data(backup.utf8)
            $0.backupReview = Self.review
        }
        let app = Fixture.app(engine)
        await app.start()
        return app
    }

    /// Every one changed from its default.
    private func chosen(in app: AppModel) -> DevicePreferences {
        var chosen = DevicePreferences(defaults: app.deviceDefaults)
        chosen.appearance = .dark
        chosen.themeColors = .nord
        chosen.inboxType = .starredFirst
        chosen.accountNames = false
        chosen.inboxZero = .classic
        chosen.spaceButtonSide = .left
        chosen.swipes = Swipes(right: .star, left: .read, leftFull: .none)
        chosen.afterHandling = .next
        chosen.usageCounts = false
        chosen.snoozeTime = 17 * 60 + 30
        chosen.snoozeOnlyIfNoReply = true
        chosen.notificationButtons = [.trash]
        chosen.notificationSound = .bell
        return chosen
    }

    private func importing(_ bytes: Data, into app: AppModel) async {
        let done = await app.importSettingsBackup(PendingBackupImport(name: "Nimbra Settings.json", bytes: bytes, review: Self.review))
        #expect(done == Self.review)
    }

    private func ios(_ json: String) -> Data {
        Data(#"{"nimbra":"settings","app":{"ios":\#(json)}}"#.utf8)
    }

    // MARK: Export, then import

    @Test func everySettingGoesOutAndComesBack() async throws {
        let from = await app(backup: #"{"nimbra":"settings","app":{"mac":{"shortcuts":{"archive":"e"}}}}"#)
        let picked = chosen(in: from)
        picked.save(to: from.deviceDefaults)
        await from.setNotifies(false, for: "o1")
        let backup = try #require(await from.makeSettingsBackup())

        let file = try #require(try JSONSerialization.jsonObject(with: backup.bytes) as? [String: Any])
        #expect(file["nimbra"] as? String == "settings")
        let parts = try #require(file["app"] as? [String: Any])
        // The Mac's part stays as the engine wrote it.
        #expect(parts["mac"] is [String: Any])
        let ios = try #require(parts["ios"] as? [String: Any])
        #expect(ios["appearance"] as? String == "dark")
        #expect(ios["themeColors"] as? String == "nord")
        #expect(ios["inboxType"] as? String == "starred-first")
        #expect(ios["accountNames"] as? Bool == false)
        #expect(ios["inboxZero"] as? String == "classic")
        #expect(ios["spaceButtonSide"] as? String == "left")
        #expect(ios["swipes"] as? [String: String] == ["right": "star", "left": "read", "leftFull": "none"])
        #expect(ios["afterHandling"] as? String == "next")
        #expect(ios["usageCounts"] as? Bool == false)
        #expect(ios["snoozeTime"] as? Int == 1050)
        #expect(ios["snoozeOnlyIfNoReply"] as? Bool == true)
        #expect(ios["notificationButtons"] as? [String] == ["trash"])
        #expect(ios["notificationSound"] as? String == "bell.wav")
        #expect(ios["accountNotifications"] as? [String: Bool] == ["ana@gmail.com": true, "ana@outlook.com": false])

        let to = await app()
        #expect(DevicePreferences(defaults: to.deviceDefaults) != picked)
        await importing(backup.bytes, into: to)
        #expect(DevicePreferences(defaults: to.deviceDefaults) == picked)
        // Notifications follow at once.
        #expect(to.notificationSoundOption == .bell)
        #expect(to.notificationsMuted == ["o1"])
        #expect((to.notifier as! FakeNotifier).buttons == [.trash])
    }

    @Test func anAccountsSwitchFollowsItsAddressNotItsId() async {
        let to = await app()
        // Another device's ids; the addresses are this one's, in another case.
        await importing(ios(#"{"accountNotifications":{"ANA@gmail.com":false,"someone@example.com":false}}"#), into: to)
        #expect(to.notificationsMuted == ["g1"])
        // Only the accounts the file names change.
        await importing(ios(#"{"accountNotifications":{"ana@gmail.com":true}}"#), into: to)
        #expect(to.notificationsMuted.isEmpty)
    }

    /// The engine's part of the file is the newer one: another device may have written it
    /// and carried this iPhone's old switches along.
    @Test func theEnginesOwnSwitchComesBeforeTheIPhonesOld() async {
        let to = await app()
        let file = #"{"nimbra":"settings","accounts":[{"email":"ana@gmail.com","notifications_muted":false}],"app":{"ios":{"accountNotifications":{"ana@gmail.com":false,"ana@outlook.com":false}}}}"#
        await importing(Data(file.utf8), into: to)
        #expect(to.notificationsMuted == ["o1"])
    }

    // MARK: Checked values

    @Test func unknownOrWrongTypedValuesLeaveTheCurrentOnes() async {
        let to = await app()
        let current = chosen(in: to)
        current.save(to: to.deviceDefaults)
        let bad = ios(#"""
        {"appearance":"purple","themeColors":7,"inboxType":true,"accountNames":1,"inboxZero":null,"spaceButtonSide":"top",
         "swipes":{"right":"explode","left":5,"leftFull":["trash"]},"afterHandling":"explode","usageCounts":"yes",
         "snoozeTime":99999,"snoozeOnlyIfNoReply":0,"notificationButtons":["done","bogus"],
         "notificationSound":"siren.caf","accountNotifications":{"ana@outlook.com":"on"}}
        """#)
        await importing(bad, into: to)
        #expect(DevicePreferences(defaults: to.deviceDefaults) == current)

        // Not a whole number of minutes, a switch as a number, a list that is not one.
        await importing(ios(#"{"snoozeTime":600.5,"usageCounts":1,"notificationButtons":"done","swipes":"star"}"#), into: to)
        #expect(DevicePreferences(defaults: to.deviceDefaults) == current)
    }

    @Test func theValidValuesBesideBadOnesAreApplied() async {
        let to = await app()
        await importing(ios(#"{"appearance":"light","themeColors":"nope","swipes":{"right":"trash","left":"explode"},"snoozeTime":480}"#), into: to)
        let now = DevicePreferences(defaults: to.deviceDefaults)
        #expect(now.appearance == .light)
        #expect(now.themeColors == .nimbra)
        #expect(now.swipes == Swipes(right: .trash, left: Swipes.standard.left, leftFull: Swipes.standard.leftFull))
        #expect(now.snoozeTime == 480)
    }

    @Test func aBackupWithoutThisIphonesPartChangesNothingHere() async {
        for bytes in [
            Data(#"{"nimbra":"settings"}"#.utf8),
            // A Mac's: its own keys are never read here.
            Data(#"{"nimbra":"settings","app":{"mac":{"swipes":{"right":"trash"}},"shortcuts":{}}}"#.utf8),
            // An `ios` that is not an object.
            Data(#"{"nimbra":"settings","app":{"ios":"dark"}}"#.utf8),
        ] {
            let to = await app()
            await importing(bytes, into: to)
            for key in [Appearance.key, ThemeColors.key, InboxType.key, ListLook.accountNamesKey, InboxZeroLook.key, SpaceButtonSide.key, Swipes.Key.right, UsageCounts.onKey, SnoozeDefaults.timeKey] {
                #expect(to.deviceDefaults.object(forKey: key) == nil, "\(key) was written")
            }
            #expect((to.notifier as! FakeNotifier).buttons == nil)
        }
    }
}
