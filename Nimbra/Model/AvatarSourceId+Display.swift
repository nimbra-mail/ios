import Foundation
import NimbraCore

/// How a source of senders' pictures reads in Settings › Appearance › Profile pictures.
nonisolated extension AvatarSourceId {
    var title: LocalizedStringResource {
        switch self {
        case .apple: "Apple Contacts"
        case .accounts: "Account contacts"
        case .business: "Business logos"
        case .gravatar: "Gravatar"
        case .website: "Website icons"
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .apple: .circleUser
        case .accounts: .users
        case .business: .mail
        case .gravatar: .user
        case .website: .link
        }
    }
}
