import Foundation
import NimbraCore

/// The demo senders' pictures, so previews and the demo launch show pictures beside
/// initials: logos for the companies whose mail passed its checks, photos for two people,
/// and an icon for the studio's website (off until Website icons is turned on).
nonisolated extension SampleData {
    static let businessLogos: [String: SamplePicture] = [
        stripe.email: SamplePicture(color: 0x4F46E5, mark: .dot),
        linear.email: SamplePicture(color: 0x3B3F6B, mark: .dot),
        tap.email: SamplePicture(color: 0x0F766E, mark: .dot),
        airbnb.email: SamplePicture(color: 0xBE185D, mark: .dot),
    ]

    static let gravatars: [String: SamplePicture] = [
        mira.email: SamplePicture(color: 0x7C6FD6, mark: .person),
        jonah.email: SamplePicture(color: 0x2F9E77, mark: .person),
    ]

    /// By domain.
    static let websiteIcons: [String: SamplePicture] = [
        "northwind.studio": SamplePicture(color: 0x1F2937, mark: .square),
        "pike.dev": SamplePicture(color: 0xB45309, mark: .square),
    ]

    /// The engine's defaults: Apple Contacts and Business Logos on, Gravatar, Website Icons and Google Icons off.
    static let avatarSources = [
        AvatarSource(id: .apple, enabled: true),
        AvatarSource(id: .business, enabled: true),
        AvatarSource(id: .gravatar, enabled: false),
        AvatarSource(id: .website, enabled: false),
        AvatarSource(id: .google, enabled: false),
    ]

    /// The demo's mail all passed its checks, except what the accounts sent themselves.
    static func authenticity(of sender: Person?) -> Authenticity {
        guard let sender, !accounts.contains(where: { $0.email == sender.email }) else { return .unknown }
        return .pass
    }

    /// The picture the engine would find for `address` in `sources`' order, as the
    /// engine decides: none for mail that failed its checks, logos only for mail that passed.
    /// `systemAddresses`: the addresses on the Apple Contacts cards the engine keeps.
    static func picture(
        address: String, authenticity: Authenticity, sources: [AvatarSource], systemAddresses: Set<String> = []
    ) -> (picture: SamplePicture, source: AvatarSourceId)? {
        guard authenticity != .fail else { return nil }
        let address = address.lowercased()
        let domain = address.split(separator: "@").last.map(String.init) ?? ""
        for source in sources where source.enabled {
            let found: SamplePicture? = switch source.id {
            // Only the cards handed over, so nothing until Apple Contacts is on.
            case .apple: authenticity != .fail && systemAddresses.contains(address) ? systemContactPhotos[address] : nil
            case .business: authenticity == .pass ? businessLogos[address] : nil
            case .gravatar: gravatars[address]
            case .website, .google: websiteIcons[domain]
            }
            if let found { return (picture: found, source: source.id) }
        }
        return nil
    }

    /// The provider's photo of a sample account: the Gmail one has one, the other none.
    static func providerPhoto(_ accountId: String) -> Data? {
        accountId == work.id ? SamplePicture(color: 0x6B5BD6, mark: .person).png(pixels: 192) : nil
    }
}
