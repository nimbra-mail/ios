import Foundation
import NimbraCore

/// Settings › Privacy: clearing the mail kept on this iPhone.
extension AppModel {
    /// Clears what every account keeps on this iPhone, as the Mac's Privacy does: the
    /// lists and threads, the snoozes and reminders kept here, what waits for the
    /// connection, the blocked senders, the learnt addresses and senders' pictures. The
    /// server's mail, the sign-ins and the settings stay. What the app shows of them goes
    /// too, and the inbox downloads again.
    func clearKeptMail() async {
        guard !isClearingKeptMail else { return }
        isClearingKeptMail = true
        defer { isClearingKeptMail = false }
        await engine { engine in
            engine.clearKeptMail()
            try engine.clearAvatarCache()
        }
        pictures.clear()
        // Nothing is kept now, so no inbox is known to be empty until it is listed again.
        for account in allAccounts { firstSyncStore.forget(account.id) }
        listings = [:]
        opened = [:]
        snoozedThreads = [:]
        snoozes = [:]
        blockedSenders = [:]
        waitingMessages = [:]
        queuedChanges = [:]
        unreadable = []
        unreadableReasons = [:]
        remoteImages = [:]
        contactsLearnt = []
        accountPhotos = [:]
        everyPerAccount = [:]
        everyMessagesNext = [:]
        people = []
        // What came from Apple Contacts goes too, and the switch goes off, as on the Mac.
        await systemContacts.reset()
        // A chosen picture is kept; the others come back as the engine has them.
        await reloadAccountPhotos()
        await showInbox()
    }
}
