import SwiftUI

extension PasswordRefusal {
    /// "How?" under a refusal that wants an app password: the help page on making one.
    var appPasswordLink: (title: LocalizedStringKey, label: LocalizedStringKey, url: URL)? {
        help.map { (title: "How?", label: "How to make an app password", url: $0) }
    }
}
