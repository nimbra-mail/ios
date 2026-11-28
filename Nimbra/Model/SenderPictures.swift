import NimbraCore
import UIKit

/// Senders' pictures for the avatars on screen. An avatar shows its initials at once and
/// says it is showing (`show`) and gone (`hide`), with the slot it draws from; the pictures
/// already kept on the device are read for every avatar of the frame together, and the rest
/// are asked of the network, four at a time, for the avatars still on screen. Each picture
/// is decoded at its size off the main actor, then set in the slots of the avatars that
/// show it, so no other avatar redraws.
///
/// A missing picture is not asked for again for a day; a failure (offline, a server error)
/// is asked for again the next time its avatar shows, or on `retry`.
final class SenderPictures {
    /// A picture ready to draw, and the source it came from.
    private nonisolated struct Found: Sendable {
        let image: UIImage
        let source: AvatarSourceId
    }

    private var host: EngineHost?
    /// The slots of the avatars that show each picture now.
    private var shown: [SenderPictureKey: [SenderPictureSlot]] = [:]
    private var found: [SenderPictureKey: Found] = [:]
    /// Found before the sources changed: still drawn until the new answer comes.
    private var stale: Set<SenderPictureKey> = []
    /// When a picture was found missing.
    private var missing: [SenderPictureKey: Date] = [:]
    /// Could not be asked now (offline, a server error).
    private var failed: Set<SenderPictureKey> = []
    /// To look up in what the device keeps, with the next read.
    private var toRead: Set<SenderPictureKey> = []
    /// To ask the network for, oldest first.
    private var toAsk: [SenderPictureKey] = []
    private var waiting: Set<SenderPictureKey> = []
    private var asking: Set<SenderPictureKey> = []
    private var reading: Task<Void, Never>?
    private var askers: [UUID: Task<Void, Never>] = [:]
    /// Moves on when the sources change or the pictures are cleared: answers asked for
    /// before then are not shown.
    private var generation = 0
    var now: () -> Date = { .now }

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
        if !shown.isEmpty { lookAgain(keeping: { _ in true }) }
    }

    /// An avatar drawing from `slot` shows `key`'s picture.
    func show(_ key: SenderPictureKey, in slot: SenderPictureSlot) {
        var slots = shown[key] ?? []
        if !slots.contains(where: { $0 === slot }) { slots.append(slot) }
        shown[key] = slots
        draw(found[key]?.image, in: slot)
        guard needsLooking(key) else { return }
        toRead.insert(key)
        scheduleRead()
    }

    /// The avatar drawing from `slot` went away: a picture not asked for yet no longer is.
    func hide(_ key: SenderPictureKey, in slot: SenderPictureSlot) {
        guard var slots = shown[key] else { return }
        slots.removeAll { $0 === slot }
        shown[key] = slots.isEmpty ? nil : slots
    }

    /// The sources or their order changed: every picture on screen is looked up again. One
    /// from a source now off goes at once; the others stay until their new answer comes.
    func sourcesChanged(_ sources: [AvatarSource]) {
        let enabled = Set(sources.filter(\.enabled).map(\.id))
        lookAgain { enabled.contains($0) }
    }

    /// An account's contacts synced: every picture on screen is looked up again, as a
    /// contact's photo may have come or gone. The ones shown stay until their answer comes.
    func contactsSynced() {
        lookAgain { _ in true }
    }

    /// An account's contacts were forgotten (turned off, the account removed): a picture
    /// from the accounts' contacts goes at once, and every picture on screen is looked up again.
    func contactsForgotten() {
        lookAgain { $0 != .accounts }
    }

    /// Apple Contacts were forgotten (access gone, switched off): a picture from them goes
    /// at once, and every picture on screen is looked up again.
    func systemContactsForgotten() {
        lookAgain { $0 != .apple }
    }

    /// The pictures kept were cleared (Settings › Privacy): none is shown until found again.
    func clear() {
        lookAgain { _ in false }
    }

    /// Asks again for the pictures on screen that could not be asked for: when the
    /// connection or the app is back.
    func retry() {
        let keys = failed.filter { isShown($0) }
        failed = []
        for key in keys where needsLooking(key) { wait(key) }
        startAskers()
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
        if waiting.contains(key) || asking.contains(key) { return false }
        if found[key] != nil { return stale.contains(key) }
        if let since = missing[key], now().timeIntervalSince(since) < Self.missingFor { return false }
        return true
    }

    private func lookAgain(keeping keeps: (AvatarSourceId) -> Bool) {
        generation += 1
        missing = [:]
        failed = []
        toAsk = []
        waiting = []
        found = found.filter { isShown($0.key) && keeps($0.value.source) }
        stale = Set(found.keys)
        for (key, slots) in shown where found[key] == nil {
            for slot in slots { draw(nil, in: slot) }
        }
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
            let answers = (try? await host.call { engine -> [Found?] in
                var answers: [Found?] = []
                answers.reserveCapacity(requests.count)
                for start in stride(from: 0, to: requests.count, by: limit) {
                    let chunk = Array(requests[start..<min(start + limit, requests.count)])
                    let pictures = engine.cachedSenderPictures(requests: chunk)
                    for (offset, request) in chunk.enumerated() {
                        answers.append(offset < pictures.count ? SenderPictures.decoded(pictures[offset], pixels: request.pixels) : nil)
                    }
                }
                return answers
            }) ?? []
            if generation == self.generation {
                for (index, key) in keys.enumerated() {
                    if index < answers.count, let answer = answers[index] {
                        keep(answer, for: key)
                    } else if isShown(key) {
                        wait(key)
                    } else if stale.contains(key) {
                        forget(key)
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
            if isShown(key), !asking.contains(key), found[key] == nil || stale.contains(key) { return key }
        }
        return nil
    }

    private func ask(_ key: SenderPictureKey) async {
        guard let host else { return }
        asking.insert(key)
        defer { asking.remove(key) }
        let generation = generation
        let request = key.request
        let result: Result<Found?, MailError>
        do throws(MailError) {
            let answer = try await host.call { engine -> Found? in
                try engine.senderPicture(address: request.address, authenticity: request.authenticity, pixels: request.pixels)
                    .flatMap { SenderPictures.decoded($0, pixels: request.pixels) }
            }
            result = .success(answer)
        } catch {
            result = .failure(error)
        }
        guard generation == self.generation else {
            if isShown(key) {
                toRead.insert(key)
                scheduleRead()
            }
            return
        }
        failed.remove(key)
        switch result {
        case .success(let answer?):
            keep(answer, for: key)
        case .success(.none):
            forget(key)
            missing[key] = now()
        case .failure:
            // Not kept: asked again when it shows again, or on `retry`. A stale picture
            // stays until then.
            failed.insert(key)
        }
        trim()
    }

    private func keep(_ answer: Found, for key: SenderPictureKey) {
        found[key] = answer
        stale.remove(key)
        for slot in shown[key] ?? [] { draw(answer.image, in: slot) }
    }

    private func forget(_ key: SenderPictureKey) {
        found[key] = nil
        stale.remove(key)
        for slot in shown[key] ?? [] { draw(nil, in: slot) }
    }

    /// Sets the slot's picture only when it is another one, so its avatar redraws only then.
    private func draw(_ image: UIImage?, in slot: SenderPictureSlot) {
        if slot.image !== image { slot.image = image }
    }

    private func trim() {
        if found.count > Self.keptAtMost {
            found = found.filter { isShown($0.key) }
            stale.formIntersection(found.keys)
        }
        if missing.count > Self.keptAtMost { missing = missing.filter { isShown($0.key) } }
        if failed.count > Self.keptAtMost { failed = failed.filter { isShown($0) } }
    }

    /// The picture as an image that fills `pixels` square, keeping its proportions,
    /// decoded now so drawing it costs nothing. Nil for bytes that are not an image.
    private nonisolated static func decoded(_ picture: SenderPicture?, pixels: UInt32) -> Found? {
        guard let picture, let image = UIImage(data: picture.bytes, scale: 1) else { return nil }
        let shortest = min(image.size.width, image.size.height)
        guard shortest > 0 else { return nil }
        let scale = CGFloat(pixels) / shortest
        let size = CGSize(width: (image.size.width * scale).rounded(), height: (image.size.height * scale).rounded())
        guard let drawn = image.preparingThumbnail(of: size) ?? image.preparingForDisplay() else { return nil }
        return Found(image: drawn, source: picture.source)
    }
}
