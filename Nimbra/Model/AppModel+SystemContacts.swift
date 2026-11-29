import Foundation
import NimbraCore

/// Apple Contacts (`SystemContacts`), as on the Mac: one switch in Settings › Privacy &
/// Security, off until turned on, read on this iPhone only and never sent anywhere. Kept
/// current while the app is in front; Clear and signing out of the last account forget the
/// cards and turn it off.
extension AppModel {
    /// Reads the cards once the launch has shown the accounts, then again after each change
    /// to the store, until the task is cancelled (the app leaves the front). Never asks for
    /// access, and does nothing while the switch is off.
    func keepSystemContactsCurrent() async {
        guard phase != .launching else { return }
        systemContacts.use(myAddresses: accounts.map(\.email))
        // After the first frame of what the launch shows.
        await Task.yield()
        await systemContacts.keepCurrent()
    }

    /// The switch: on asks iOS the first time, then reads the cards; off forgets them in
    /// the engine (their names in suggestions and People, their photos).
    func setSystemContactsOn(_ isOn: Bool) async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        await systemContacts.setOn(isOn)
    }

    /// Try Again, after the cards could not be read.
    func retrySystemContacts() async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        await systemContacts.retry()
    }

    /// The person closed the picker of the cards Nimbra may read (limited access): it
    /// reports only those added, so all of them are read again.
    func systemContactsPickerClosed() async {
        systemContacts.use(myAddresses: accounts.map(\.email))
        await systemContacts.pickerClosed()
    }

    /// Apple Contacts is on and allowed, so its source can show pictures.
    var appleContactsAreOn: Bool {
        systemContacts.isReading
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
    /// a new photo shows and a removed one goes; the user's own card may give an account
    /// its picture.
    func systemContactsChanged() async {
        await loadAvatarSources()
        if !avatarSources.isEmpty { pictures.sourcesChanged(avatarSources) }
        await reloadAccountPhotos()
    }

    /// The engine forgot every card (switched off, access gone, cleared): their photos go
    /// at once, and so do the people Search offers, which may be theirs.
    func systemContactsForgotten() {
        people = []
        pictures.systemContactsForgotten()
        Task { await reloadAccountPhotos() }
    }
}
