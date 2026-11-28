import SwiftUI

extension AppleContactsRow.Status {
    /// The line under Apple Contacts in Settings › Contacts.
    var text: Text {
        switch self {
        case .contacts(let count): Text("^[\(count) contact](inflect: true)")
        case .syncing: Text("Syncing…")
        case .offInSettings: Text("Off in Settings")
        case .notAllowed: Text("Not allowed on this iPhone")
        }
    }
}
