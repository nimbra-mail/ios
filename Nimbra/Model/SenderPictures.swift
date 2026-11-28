import NimbraCore
import Observation
import UIKit

/// Senders' pictures for the avatars on screen. An avatar shows its initials at once and
/// says it is showing (`show`) and gone (`hide`); the pictures already kept on the device
/// are read for every avatar of the frame together, and the rest are asked of the network,
/// four at a time, for the avatars still on screen. Each picture is decoded at its size off
/// the main actor before it is shown.
///
/// A missing picture is not asked for again for a day; a failure (offline, a server error)
/// is asked for again the next time its avatar shows.
@Observable
final class SenderPictures {
    /// The pictures found, ready to draw.
    private(set) var images: [SenderPictureKey: UIImage] = [:]

    @ObservationIgnored private var host: EngineHost?
    /// How many avatars show each picture now.
    @ObservationIgnored private var shown: [SenderPictureKey: Int] = [:]
    /// When a picture was found missing.
    @ObservationIgnored private var missing: [SenderPictureKey: Date] = [:]
    /// To look up in what the device keeps, with the next read.
    @ObservationIgnored private var toRead: Set<SenderPictureKey> = []
    /// To ask the network for, oldest first.
    @ObservationIgnored private var toAsk: [SenderPictureKey] = []
    @ObservationIgnored private var waiting: Set<SenderPictureKey> = []
    @ObservationIgnored private var asking: Set<SenderPictureKey> = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    @ObservationIgnored private var askers: [UUID: Task<Void, Never>] = [:]
    /// Moves on when the sources change or the pictures are cleared: answers asked for
    /// before then are not shown.
    @ObservationIgnored private var generation = 0
    @ObservationIgnored var now: () -> Date = { .now }

    /// At most this many pictures are asked of the network at once.
    static let askingAtOnce = 4
    /// How long a missing picture stays missing before it is asked for again.
    static let missingFor: TimeInterval = 24 * 60 * 60
    /// The most pictures the engine reads from the device in one call.
    static let readLimit = 1000
    /// Past this many pictures or misses, those of avatars no longer on screen are let go.
    static let keptAtMost = 200

    /// The engine the pictures come from, once it is open.
    func attach(_ host: EngineHost) {
        self.host = host
        if !shown.isEmpty { lookAgain(keepingImages: true) }
    }

    /// An avatar for `key` is on screen.
    func show(_ key: SenderPictureKey) {
        shown[key, default: 0] += 1
        guard needsLooking(key) else { return }
        toRead.insert(key)
        scheduleRead()
    }

    /// An avatar for `key` went away: a picture not asked for yet no longer is.
    func hide(_ key: SenderPictureKey) {
        guard let count = shown[key] else { return }
        shown[key] = count > 1 ? count - 1 : nil
    }

    /// The sources or their order changed: every picture on screen is looked up again,
    /// shown as it is until its new answer comes.
    func sourcesChanged() {
        lookAgain(keepingImages: true)
    }

    /// The pictures kept were cleared (Settings › Privacy): none is shown until found again.
    func clear() {
        lookAgain(keepingImages: false)
    }

    /// Returns once nothing is being looked up.
    func settled() async {
        while true {
            if let reading {
                await reading.value
            } else if let asker = askers.values.first {
                await asker.value
            } else {
                return
            }
        }
    }

    // MARK: Looking up

    private func isShown(_ key: SenderPictureKey) -> Bool {
        shown[key] != nil
    }

    private func needsLooking(_ key: SenderPictureKey) -> Bool {
        if images[key] != nil || waiting.contains(key) || asking.contains(key) { return false }
        if let since = missing[key], now().timeIntervalSince(since) < Self.missingFor { return false }
        return true
    }

    private func lookAgain(keepingImages: Bool) {
        generation += 1
        missing = [:]
        toAsk = []
        waiting = []
        images = keepingImages ? images.filter { isShown($0.key) } : [:]
        toRead = Set(shown.keys)
        scheduleRead()
    }

    private func scheduleRead() {
        guard reading == nil, !toRead.isEmpty else { return }
        reading = Task { [weak self] in
            // The other avatars of this frame join the same read.
            await Task.yield()
            await self?.read()
        }
    }

    /// Reads what the device keeps for the avatars waiting, then asks for the rest.
    private func read() async {
        let keys = Array(toRead.filter { isShown($0) })
        toRead = []
        if let host, !keys.isEmpty {
            let generation = generation
            let requests = keys.map(\.request)
            let limit = Self.readLimit
            let found = (try? await host.call { engine -> [UIImage?] in
                var found: [UIImage?] = []
                for start in stride(from: 0, to: requests.count, by: limit) {
                    let chunk = Array(requests[start..<min(start + limit, requests.count)])
                    let pictures = engine.cachedSenderPictures(requests: chunk)
                    for (offset, request) in chunk.enumerated() {
                        found.append(offset < pictures.count ? SenderPictures.decoded(pictures[offset], pixels: request.pixels) : nil)
                    }
                }
                return found
            }) ?? []
            if generation == self.generation {
                for (index, key) in keys.enumerated() {
                    if index < found.count, let image = found[index] {
                        images[key] = image
                    } else {
                        if images[key] != nil { images[key] = nil }
                        if isShown(key) { wait(key) }
                    }
                }
                trim()
            } else {
                toRead.formUnion(keys.filter { isShown($0) })
            }
        }
        startAskers()
        reading = nil
        scheduleRead()
    }

    private func wait(_ key: SenderPictureKey) {
        guard waiting.insert(key).inserted else { return }
        toAsk.append(key)
    }

    private func startAskers() {
        while askers.count < min(Self.askingAtOnce, toAsk.count) {
            let id = UUID()
            askers[id] = Task { [weak self] in
                await self?.askWhileWaiting()
                self?.askers[id] = nil
            }
        }
    }

    private func askWhileWaiting() async {
        while let key = nextToAsk() {
            await ask(key)
        }
    }

    /// The next picture still on screen and not found yet.
    private func nextToAsk() -> SenderPictureKey? {
        while !toAsk.isEmpty {
            let key = toAsk.removeFirst()
            waiting.remove(key)
            if isShown(key), images[key] == nil, !asking.contains(key) { return key }
        }
        return nil
    }

    private func ask(_ key: SenderPictureKey) async {
        guard let host else { return }
        asking.insert(key)
        defer { asking.remove(key) }
        let generation = generation
        let request = key.request
        let image: UIImage?
        do throws(MailError) {
            image = try await host.call { engine -> UIImage? in
                try engine.senderPicture(address: request.address, authenticity: request.authenticity, pixels: request.pixels)
                    .flatMap { SenderPictures.decoded($0, pixels: request.pixels) }
            }
        } catch {
            // Not kept: asked again when it shows again.
            return
        }
        guard generation == self.generation else {
            if isShown(key) {
                toRead.insert(key)
                scheduleRead()
            }
            return
        }
        if let image {
            images[key] = image
        } else {
            missing[key] = now()
        }
        trim()
    }

    private func trim() {
        if images.count > Self.keptAtMost { images = images.filter { isShown($0.key) } }
        if missing.count > Self.keptAtMost { missing = missing.filter { isShown($0.key) } }
    }

    /// The picture as an image of `pixels` square, decoded now so drawing it costs nothing.
    /// Nil for bytes that are not an image.
    private nonisolated static func decoded(_ picture: SenderPicture?, pixels: UInt32) -> UIImage? {
        guard let picture, let image = UIImage(data: picture.bytes, scale: 1) else { return nil }
        let side = CGFloat(pixels)
        return image.preparingThumbnail(of: CGSize(width: side, height: side)) ?? image.preparingForDisplay()
    }
}
