import CoreGraphics
import Foundation
import NimbraCore

/// Whose picture to show and at what size: the address, how far its mail was vouched for,
/// and the pixels it is drawn at. The same address with another authenticity is another
/// picture, so a forged message never shows the face of the real sender's mail.
nonisolated struct SenderPictureKey: Hashable, Sendable {
    let address: String
    let authenticity: Authenticity
    let pixels: UInt32

    /// The sizes the engine keeps pictures at.
    static let buckets: [UInt32] = [32, 64, 128, 256, 512]

    /// Nil for someone with no address.
    init?(person: Person, authenticity: Authenticity, points: CGFloat, scale: CGFloat) {
        let address = person.email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@") else { return nil }
        self.init(address: address, authenticity: authenticity, pixels: Self.pixels(points: points, scale: scale))
    }

    init(address: String, authenticity: Authenticity, pixels: UInt32) {
        self.address = address
        self.authenticity = authenticity
        self.pixels = pixels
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
