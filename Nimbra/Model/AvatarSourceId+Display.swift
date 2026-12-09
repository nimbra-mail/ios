import Foundation
import NimbraCore

/// How a source of senders' pictures reads in Settings › Appearance › Profile Pictures, in
/// the Mac's words: what it shows and who learns what from it.
nonisolated extension AvatarSourceId {
    var title: LocalizedStringResource {
        switch self {
        case .apple: "Apple Contacts"
        case .business: "Business Logos"
        case .gravatar: "Gravatar"
        case .website: "Website Icons"
        case .google: "Google Icons"
        }
    }

    var detail: LocalizedStringResource {
        switch self {
        case .apple: "The photo on a person's card in your contacts. Read on this iPhone and never sent anywhere."
        case .business: "A company's own logo, only on mail proven to come from it."
        case .gravatar: "The picture people set on Gravatar. Gravatar gets a hash of their address, which can be matched to it, and your IP address."
        case .website: "The icon of the sender's company website. That website sees your IP address."
        case .google: "The same icon as Google keeps it, for websites that turn apps away. Google sees the sender's domain and your IP address."
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .apple: .users
        case .business: .mail
        case .gravatar: .user
        case .website: .link
        case .google: .search
        }
    }
}
