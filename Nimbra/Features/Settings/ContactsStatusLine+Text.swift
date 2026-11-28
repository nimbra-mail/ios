import SwiftUI

extension ContactsStatusLine {
    /// The line as Settings › Contacts shows it, under the account's address.
    var text: Text {
        switch self {
        case .contacts(let count): Text("^[\(Int(count)) contact](inflect: true)")
        case .syncing(let done) where done == 0: Text("Syncing…")
        case .syncing(let done): Text("Syncing · ^[\(Int(done)) contact](inflect: true)")
        case .failed(let message): Text(verbatim: message)
        case .syncsAgain(let date): Text("Syncs again at \(date.formatted(date: .omitted, time: .shortened))")
        case .notAvailable: Text("Not available for this account")
        case .notSignedIn: Text("Not signed in")
        }
    }

    /// A failure reads in the warning colour; everything else is plain.
    var isProblem: Bool {
        switch self {
        case .failed: true
        case .contacts, .syncing, .syncsAgain, .notAvailable, .notSignedIn: false
        }
    }
}
