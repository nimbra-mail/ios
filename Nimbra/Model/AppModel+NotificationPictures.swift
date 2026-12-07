import Foundation
import NimbraCore
import Synchronization

/// The sender's picture on a new-mail notification, found as an avatar's is
/// (`SenderPictures`): the user's own account picture for their own address, else what the
/// device keeps, else the sources on in Settings › Appearance › Profile Pictures, in their
/// order and with their rule (none for mail whose authentication failed; a brand logo only
/// for mail that passed DMARC). Nothing found: the notification shows as before.
extension AppModel {
    /// `notes`, each with its sender's picture when there is one.
    func withPictures(_ notes: [MailNotification]) async -> [MailNotification] {
        var pictured: [MailNotification] = []
        for note in notes { pictured.append(await withPicture(note)) }
        return pictured
    }

    /// `note` with its sender's picture when there is one.
    func withPicture(_ note: MailNotification) async -> MailNotification {
        guard let sender = note.sender, note.picture == nil, sender.authenticity != .fail else { return note }
        var note = note
        note.picture = await notificationPicture(sender)
        return note
    }

    /// How long a notification waits for its sender's picture from the network. A silent
    /// push or a background refresh gets about 30 seconds from iOS, and a picture source
    /// can take longer than that (a slow site, a lookup already running for the address):
    /// the notification must be posted first. A picture found later is kept for the next.
    static let pictureWait: Duration = .seconds(3)

    /// The sender's picture as iOS is given it (`SenderIntent.picture`). Disk, then the
    /// network for the sources that are on, for at most `pictureWait`.
    private func notificationPicture(_ sender: MailNotification.From) async -> Data? {
        let key = SenderPictureKey(address: sender.address.lowercased(), authenticity: sender.authenticity, pixels: UInt32(SenderIntent.pixels))
        let kept = await engine { engine -> Data? in
            if let own = engine.ownPicture(address: key.address, held: key.held) { return own.bytes }
            return (engine.cachedSenderPictures(requests: [key.request]).first ?? nil)?.bytes
        }
        if let kept = kept ?? nil { return SenderIntent.picture(kept) }
        let found = await Self.first(within: Self.pictureWait, clock: clock) { [weak self] () async -> Data? in
            // A failure (offline, a server error) only means no picture: it is not the
            // mail's, so it says nothing about the account.
            let bytes = await self?.engine { engine in
                try? engine.senderPicture(address: key.address, authenticity: key.authenticity, pixels: key.pixels)?.bytes
            }
            return bytes ?? nil
        }
        return found.flatMap(SenderIntent.picture)
    }

    /// `work`'s answer, or nil once `wait` has passed: the work goes on, unwaited for.
    private static func first<T: Sendable>(within wait: Duration, clock: AppClock, _ work: @escaping @Sendable () async -> T?) async -> T? {
        let race = FirstAnswer<T?>()
        return await withCheckedContinuation { continuation in
            Task { race.finish(await work(), continuation) }
            Task {
                try? await clock.sleep(wait)
                race.finish(nil, continuation)
            }
        }
    }
}

/// The first of two answers wins; the other is dropped.
private final class FirstAnswer<T: Sendable>: Sendable {
    private let done = Mutex(false)

    func finish(_ value: T, _ continuation: CheckedContinuation<T, Never>) {
        guard done.withLock({ done in defer { done = true }; return !done }) else { return }
        continuation.resume(returning: value)
    }
}
