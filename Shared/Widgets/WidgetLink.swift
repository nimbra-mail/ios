import Foundation

/// Where a tap on a widget goes, as the Mac's links: `nimbra://inbox`, a Space's (`?space=`), an
/// account's inbox with its id after it, a conversation there (`?thread=`), and a reply to it begun (`&reply`).
/// Another app can open one too: all it ever does is show the person their own mail, or a
/// reply they have not sent.
nonisolated enum WidgetLink: Equatable, Sendable {
    case inbox
    case space(String)
    case account(String)
    case conversation(WidgetSnapshot.Conversation.ID, replies: Bool)

    private static let scheme = "nimbra"
    private static let host = "inbox"

    var url: URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = Self.host
        switch self {
        case .inbox: break
        case .space(let id): parts.queryItems = [URLQueryItem(name: "space", value: id)]
        case .account(let id): parts.path = "/" + id
        case .conversation(let id, let replies):
            parts.path = "/" + id.account
            parts.queryItems = [URLQueryItem(name: "thread", value: id.thread)] + (replies ? [URLQueryItem(name: "reply", value: nil)] : [])
            // A "+" is left as it is, which other readers take for a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacing("+", with: "%2B")
        }
        return parts.url ?? URL(string: "\(Self.scheme)://\(Self.host)")!
    }

    /// Nil for any other link.
    init?(_ url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme?.lowercased() == Self.scheme, parts.host?.lowercased() == Self.host else { return nil }
        let account = String(parts.path.drop { $0 == "/" })
        guard !account.isEmpty else {
            let space = parts.queryItems?.first { $0.name == "space" }?.value ?? ""
            self = space.isEmpty ? .inbox : .space(space)
            return
        }
        guard let thread = parts.queryItems?.first(where: { $0.name == "thread" })?.value, !thread.isEmpty else {
            self = .account(account)
            return
        }
        self = .conversation(.init(account: account, thread: thread), replies: parts.queryItems?.contains { $0.name == "reply" } == true)
    }
}
