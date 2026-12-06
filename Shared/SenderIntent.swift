import Intents
import UIKit
import UserNotifications

/// A new-mail notification as a communication notification: the sender's picture beside
/// it, as Messages and Mail show theirs, with the app's icon small on it. Used by the app
/// (`SystemNotifier`) and the Notification Service Extension alike.
///
/// Only a sender with a picture becomes one: without a picture the notification stays as it
/// was, with the app's icon. Whatever fails (no entitlement, the intent refused) leaves it
/// as it was too.
nonisolated enum SenderIntent {
    /// Who a notification is from, and their picture as `picture(_:)` made it.
    struct Sender: Equatable, Sendable {
        let name: String
        let address: String
        /// A square PNG (`picture(_:)`).
        let picture: Data
    }

    /// The side of the picture handed to iOS, in pixels: the largest it draws one at.
    static let pixels = 256

    /// `content` as a communication notification from `sender`, in the conversation of
    /// `thread` (Notification Center keeps a thread's together). `content` itself when it
    /// cannot be one.
    static func content(_ content: UNNotificationContent, from sender: Sender, thread: String) async -> UNNotificationContent {
        let person = INPerson(
            personHandle: INPersonHandle(value: sender.address, type: .emailAddress),
            nameComponents: nil,
            displayName: sender.name.isEmpty ? sender.address : sender.name,
            image: INImage(imageData: sender.picture),
            contactIdentifier: nil,
            customIdentifier: sender.address,
            isMe: false
        )
        let intent = INSendMessageIntent(
            recipients: nil,
            outgoingMessageType: .outgoingMessageText,
            content: content.body,
            speakableGroupName: nil,
            conversationIdentifier: thread,
            serviceName: nil,
            sender: person,
            attachments: nil
        )
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        do {
            try await interaction.donate()
            let updated = try content.updating(from: intent)
            // A message's notification has no subtitle: the subject leads the body instead,
            // above the first words, as the lock screen reads it.
            guard !content.subtitle.isEmpty, let shown = updated.mutableCopy() as? UNMutableNotificationContent else { return updated }
            shown.subtitle = ""
            shown.body = content.body.isEmpty ? content.subtitle : content.subtitle + "\n" + content.body
            return shown
        } catch {
            return content
        }
    }

    /// The picture as iOS is given it: `pixels` square, filled from the middle, on white so a
    /// logo drawn for a light page stays readable. Nil for bytes that are not an image.
    static func picture(_ bytes: Data) -> Data? {
        guard let image = UIImage(data: bytes), let cgImage = image.cgImage, cgImage.width > 0, cgImage.height > 0 else { return nil }
        let side = CGFloat(pixels)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let scale = max(side / CGFloat(cgImage.width), side / CGFloat(cgImage.height))
        let size = CGSize(width: CGFloat(cgImage.width) * scale, height: CGFloat(cgImage.height) * scale)
        let origin = CGPoint(x: (side - size.width) / 2, y: (side - size.height) / 2)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            image.draw(in: CGRect(origin: origin, size: size))
        }
    }
}
