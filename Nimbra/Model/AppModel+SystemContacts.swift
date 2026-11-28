import Foundation
import NimbraCore

/// Apple Contacts (`SystemContacts`): kept current while the app is in front, asked for
/// only when the person asks.
extension AppModel {
    /// Reads the cards once the launch has shown the accounts, then again after each change
    /// to the store, until the task is cancelled (the app leaves the front). Never asks for
    /// access.
    func keepSystemContactsCurrent() async {
        guard phase != .launching else { return }
        systemContacts.use(myAddresses: accounts.map(\.email))
        // After the first frame of what the launch shows.
        await Task.yield()
        await systemContacts.keepCurrent()
    }

    /// Asks for access (Settings' Connect Apple Contacts), then reads what was allowed.
    func connectSystemContacts() async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        await systemContacts.requestAccess()
    }

    /// Has the pictures follow the cards the engine keeps. Once, from `init`.
    func followSystemContacts() {
        systemContacts.changed = { [weak self] in
            guard let self else { return }
            Task { await self.systemContactsChanged() }
        }
    }

    /// The cards the engine keeps changed: the pictures on screen are looked up again, so
    /// a new photo shows and a forgotten one goes.
    func systemContactsChanged() async {
        await loadAvatarSources()
        guard !avatarSources.isEmpty else { return }
        pictures.sourcesChanged(avatarSources)
    }
}
