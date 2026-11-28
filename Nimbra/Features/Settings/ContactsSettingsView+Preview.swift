import NimbraCore
import SwiftUI

extension ContactsSettingsView {
    /// The screen on the sample mail, the account with its own servers' contacts in `state`.
    static func preview(_ state: ContactsState) -> some View {
        let app = AppModel.sample(contactsState: state)
        return NavigationStack { ContactsSettingsView() }
            .environment(app)
    }
}
