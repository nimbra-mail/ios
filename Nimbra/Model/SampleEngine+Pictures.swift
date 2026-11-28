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
        requests.prefix(1000).map { samplePicture(address: $0.address, authenticity: $0.authenticity, pixels: $0.pixels) }
            + Array(repeating: nil, count: max(requests.count - 1000, 0))
    }

    /// The sample pictures are drawn, not kept: there is nothing to clear.
    func clearAvatarCache() throws {}

    private func samplePicture(address: String, authenticity: Authenticity, pixels: UInt32) -> SenderPicture? {
        guard let found = SampleData.picture(address: address, authenticity: authenticity, sources: avatarSources()),
              let bytes = found.picture.png(pixels: pixels)
        else { return nil }
        return SenderPicture(bytes: bytes, kind: .png, source: found.source)
    }
}
