import Foundation
import NimbraCore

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

    /// The sender's picture as iOS is given it (`SenderIntent.picture`). Disk, then the
    /// network for the sources that are on.
    private func notificationPicture(_ sender: MailNotification.From) async -> Data? {
        let key = SenderPictureKey(address: sender.address.lowercased(), authenticity: sender.authenticity, pixels: UInt32(SenderIntent.pixels))
        let bytes = await engine { engine -> Data? in
            if let own = engine.ownPicture(address: key.address, held: key.held) { return own.bytes }
            if let kept = engine.cachedSenderPictures(requests: [key.request]).first ?? nil { return kept.bytes }
            // A failure (offline, a server error) only means no picture: it is not the
            // mail's, so it says nothing about the account.
            let found = try? engine.senderPicture(address: key.address, authenticity: key.authenticity, pixels: key.pixels)
            return found?.bytes
        }
        return (bytes ?? nil).flatMap(SenderIntent.picture)
    }
}
