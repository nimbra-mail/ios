import Foundation
import NimbraCore

/// Apple Contacts (`SystemContacts`): kept current while the app is in front, asked for
/// only when the person asks, switched on and off in Settings › Contacts.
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

    /// Settings › Contacts' Apple Contacts switch, shown at once: off forgets the cards in
    /// the engine (their names in suggestions and People, their photos), on reads them again.
    func setSystemContactsOn(_ isOn: Bool) async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        await systemContacts.setOn(isOn)
    }

    /// The person closed the picker of the cards Nimbra may read (limited access): it
    /// reports only those added, so all of them are read again.
    func systemContactsPickerClosed() async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        await systemContacts.pickerClosed()
    }

    /// Settings › Contacts' pull to refresh: Apple Contacts read again beside every
    /// account's sync. Returns once they are done.
    func syncEveryContacts() async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        let apple = Task { await systemContacts.sync() }
        await syncAllContacts(force: true)
        await apple.value
    }

    /// Settings' Contacts row: on when Apple Contacts or some account's contacts are; nil
    /// until every account's status is read and none of them is.
    var contactsAreOn: Bool? {
        if systemContacts.isReading || hasContactsOn { return true }
        return accounts.allSatisfy { contactsStatuses[$0.id] != nil } ? false : nil
    }

    /// Has the pictures follow the cards the engine keeps. Once, from `init`.
    func followSystemContacts() {
        systemContacts.changed = { [weak self] forgotten in
            guard let self else { return }
            if forgotten {
                systemContactsForgotten()
            } else {
                Task { await self.systemContactsChanged() }
            }
        }
    }

    /// The cards the engine keeps changed: the pictures on screen are looked up again, so
    /// a new photo shows and a removed one goes.
    func systemContactsChanged() async {
        await loadAvatarSources()
        guard !avatarSources.isEmpty else { return }
        pictures.sourcesChanged(avatarSources)
    }

    /// The engine forgot every card (access gone, switched off): their photos go at once,
    /// and so do the people Search offers, which may be theirs.
    func systemContactsForgotten() {
        people = []
        pictures.systemContactsForgotten()
    }
}
