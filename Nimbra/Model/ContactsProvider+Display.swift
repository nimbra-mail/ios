import Foundation
import NimbraCore

/// Who an account's contacts come from, as Settings › Contacts names it.
nonisolated extension ContactsProvider {
    /// The sign-in that allows them: Google's or Microsoft's page. Nil for a CardDAV
    /// server, which takes a password instead.
    var signInProvider: OAuthProvider? {
        switch self {
        case .google, .googleAuthorization: .google
        case .microsoft, .microsoftAuthorization: .microsoft
        case .cardDav: nil
        }
    }

    /// The service's name for "Connect … Contacts": Google, Microsoft, or a known
    /// CardDAV provider by the address's domain. Nil when the server is not one Nimbra
    /// knows by name.
    func serviceName(email: String) -> String? {
        switch self {
        case .google, .googleAuthorization: return "Google"
        case .microsoft, .microsoftAuthorization: return "Microsoft"
        case .cardDav: break
        }
        let domain = email.split(separator: "@").last.map { $0.lowercased() } ?? ""
        if let name = Self.cardDavServices[domain] { return name }
        if domain.hasPrefix("gmx.") { return "GMX" }
        return nil
    }

    /// Providers whose contacts Nimbra reaches over CardDAV, by mail domain.
    private static let cardDavServices: [String: String] = [
        "icloud.com": "iCloud", "me.com": "iCloud", "mac.com": "iCloud",
        "fastmail.com": "Fastmail", "fastmail.fm": "Fastmail",
        "web.de": "WEB.DE",
        "mailbox.org": "mailbox.org",
        "posteo.de": "Posteo", "posteo.net": "Posteo",
        "zoho.com": "Zoho", "zohomail.com": "Zoho",
    ]
}
