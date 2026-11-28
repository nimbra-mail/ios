import Contacts
import NimbraCore
import SwiftUI

extension ContactsSettingsView {
    /// The screen on the sample mail, the account with its own servers' contacts in `state`
    /// and the demo's Apple Contacts as iOS allows them in `apple`, switched off unless `appleOn`.
    static func preview(_ state: ContactsState, apple: CNAuthorizationStatus = .authorized, appleOn: Bool = true) -> some View {
        let app = AppModel.sample(contactsState: state, appleContacts: apple)
        return NavigationStack { ContactsSettingsView() }
            .environment(app)
            .task {
                if appleOn {
                    await app.systemContacts.sync()
                } else {
                    await app.setSystemContactsOn(false)
                }
            }
    }
}
