import Foundation
import NimbraCore

#if DEBUG
/// The demo launch's parity screens, for screenshots: `-InboxFilter unread` (02 · Inbox ·
/// Unread), `-SubjectOwnLine NO` (02 · Inbox · Subject beside), `-EveryAccount YES`
/// (06 · Mailboxes · Every account), `-NewestFirst YES`, `-TextSize large`, `-LoadImages off`
/// (remote images held back), `-ReaderImages off` (none in reader mode) and `-BadgeAllFolders YES`
/// (the badge counts all folders) through `SampleSettings`, `-ImagesFrom stripe.com,ana@example.com` (senders whose images
/// always load) and
/// `-OpenThread first` (03 · Thread, opened from the Inbox; with `-CloseThread YES`, closed
/// again 2.5 s later), or a sample thread by its id (`-OpenThread offsite`).
extension AppModel {
    func startParityDemo() {
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "InboxFilter") == "unread" { inboxFilter = .unread }
        if defaults.object(forKey: "SubjectOwnLine") != nil { preferences.subjectOwnLine = defaults.bool(forKey: "SubjectOwnLine") }
        if defaults.bool(forKey: "NewestFirst") { preferences.newestFirst = true }
        if let size = defaults.string(forKey: "TextSize"), let picked = TextSize.allCases.first(where: { "\($0)" == size }) {
            preferences.textSize = picked
        }
        if defaults.string(forKey: "LoadImages") == "off" { preferences.loadImages = false }
        // As `SampleSettings` starts them, so the preferences written back below keep them.
        if defaults.string(forKey: "ReaderImages") == "off" { preferences.readerImages = false }
        if defaults.bool(forKey: "BadgeAllFolders") { preferences.badgeAllFolders = true }
        if defaults.bool(forKey: "NotifyAllFolders") { preferences.notifyAllFolders = true }
        if defaults.bool(forKey: "GroupBySender") { preferences.groupBySender = true }
        if let list = defaults.string(forKey: "ImagesFrom") {
            preferences.imagesFrom = list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        }
        showsEveryAccount = defaults.bool(forKey: "EveryAccount")
        let shown = preferences
        Task { await engine { try $0.setPreferences(preferences: shown) } }
        // `-Calendar open`: on the calendar's page.
        if ["open", "none"].contains(defaults.string(forKey: "Calendar")) {
            Task {
                try? await Task.sleep(for: .seconds(1))
                openCalendar()
            }
        }
        // `-OpenThread first`: the Inbox's first thread opens a moment after launch, as a
        // tapped row would (the tab bar giving way to the thread's bar).
        if let open = defaults.string(forKey: "OpenThread") {
            Task {
                try? await Task.sleep(for: .seconds(2))
                let thread = open == "first" ? inboxThreads.first : inboxThreads.first { $0.id.thread == open }
                if let thread { notifiedThread = NotifiedThread(id: thread.id) }
            }
        }
    }
}
#endif

/// A launch argument of the demo launch, for screenshots; release builds never read one.
nonisolated enum DemoLaunch {
    static func bool(_ key: String) -> Bool {
        #if DEBUG
        UserDefaults.standard.bool(forKey: key)
        #else
        false
        #endif
    }

    static func string(_ key: String) -> String? {
        #if DEBUG
        UserDefaults.standard.string(forKey: key)
        #else
        nil
        #endif
    }
}
