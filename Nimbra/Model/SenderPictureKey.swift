import CoreGraphics
import Foundation
import NimbraCore

/// Whose picture to show and at what size: the address, how far its mail was vouched for,
/// whether it is the account's own copy of what the user wrote, and the pixels it is drawn
/// at. The same address with another authenticity is another picture, so a forged message
/// never shows the face of the real sender's mail.
nonisolated struct SenderPictureKey: Hashable, Sendable {
    let address: String
    let authenticity: Authenticity
    let pixels: UInt32
    /// Sent, Drafts, or a message whose `ownCopy` is true: the user's own picture with no check.
    var ownCopy = false

    /// The sizes the engine keeps pictures at.
    static let buckets: [UInt32] = [32, 64, 128, 256, 512]

    /// Nil for someone with no address.
    init?(person: Person, authenticity: Authenticity, ownCopy: Bool = false, points: CGFloat, scale: CGFloat) {
        let address = person.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@") else { return nil }
        self.init(address: address, authenticity: authenticity, pixels: Self.pixels(points: points, scale: scale), ownCopy: ownCopy)
    }

    init(address: String, authenticity: Authenticity, pixels: UInt32, ownCopy: Bool = false) {
        self.address = address
        self.authenticity = authenticity
        self.pixels = pixels
        self.ownCopy = ownCopy
    }

    /// How the mail is held, as `ownPicture` asks.
    var held: MailHeld {
        ownCopy ? .ownCopy : .received(authenticity: authenticity)
    }

    /// The smallest kept size that covers `points` on a screen of `scale`, at most the largest.
    static func pixels(points: CGFloat, scale: CGFloat) -> UInt32 {
        let needed = (points * max(scale, 1)).rounded(.up)
        return buckets.first { CGFloat($0) >= needed } ?? buckets[buckets.count - 1]
    }

    var request: SenderPictureRequest {
        SenderPictureRequest(address: address, authenticity: authenticity, pixels: pixels)
    }
}
