import Foundation
import NimbraCore

/// The sample engine's sender pictures: drawn in code for the demo senders, from the
/// sources in the order set, as the engine finds them.
nonisolated extension SampleEngine {
    func avatarSources() -> [AvatarSource] {
        settings.withLock { $0.avatarSources }
    }

    func setAvatarSources(sources: [AvatarSource]) throws {
        settings.withLock { $0.avatarSources = sources }
    }

    func senderPicture(address: String, authenticity: Authenticity, pixels: UInt32) throws -> SenderPicture? {
        samplePicture(address: address, authenticity: authenticity, pixels: pixels)
    }

    /// Nothing is fetched here, so everything is as good as kept.
    func cachedSenderPictures(requests: [SenderPictureRequest]) -> [SenderPicture?] {
        requests.enumerated().map { index, request in
            index < 1000 ? samplePicture(address: request.address, authenticity: request.authenticity, pixels: request.pixels) : nil
        }
    }

    /// The sample pictures are drawn, not kept: there is nothing to clear.
    func clearAvatarCache() throws {}

    private func samplePicture(address: String, authenticity: Authenticity, pixels: UInt32) -> SenderPicture? {
        let cards = Set(systemContacts.withLock { $0.flatMap { $0.emails.map { SystemContact.normalized($0.address) } } })
        guard let found = SampleData.picture(address: address, authenticity: authenticity, sources: avatarSources(), systemAddresses: cards),
              let bytes = found.picture.png(pixels: pixels)
        else { return nil }
        return SenderPicture(bytes: bytes, kind: .png, source: found.source)
    }
}
