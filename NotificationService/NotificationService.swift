import Foundation
import NimbraCore
import Synchronization
import UserNotifications

/// Fills in a Microsoft push's "New message" with the message itself: sender, subject and
/// the first words, with the app's thread id, actions and group, so it reads and answers
/// as the app's own notification and a tap opens the thread.
///
/// It opens no engine or settings of the app's: only `PushPeek` over the sign-ins in the
/// shared Keychain, `PushSnapshot` (which account a hint names, its address, blocked
/// senders, switch, the sound and the picture sources), and to read only, the senders'
/// pictures the app keeps in the App Group (`PushPictures`): the sender's picture shows
/// beside the notification (`SenderIntent`) when the app has found one. When the message
/// cannot be read in time it says "New message" from the account; when iOS is about to stop
/// it, the same.
nonisolated final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private let delivery = Mutex<Delivery?>(nil)

    /// The handler iOS gave, called once, with what to show if the work does not finish.
    private struct Delivery: @unchecked Sendable {
        let handler: (UNNotificationContent) -> Void
        let request: UNNotificationRequest
        var fallback: PushAlert
        /// What a notification with sound plays (Settings › Notifications › Notification sound).
        let sound: UNNotificationSound
    }

    /// How long the work may take: iOS gives about 30 seconds.
    private static let budget: TimeInterval = 24

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let secrets = KeychainItems()
        let snapshot = PushSnapshot.load(from: secrets)
        let payload = PushPayload(userInfo: request.content.userInfo)
        let account = payload.flatMap { snapshot?.accounts[$0.hint] }
        let sound = snapshot?.sound ?? true
        let fallback = PushAlert.generic(account, sound: sound)
        let chosen = NotificationSoundOption.from(savedName: snapshot?.soundName).notificationSound
        delivery.withLock { $0 = Delivery(handler: contentHandler, request: request, fallback: fallback, sound: chosen) }

        guard let payload, let snapshot, let account, case .graphMessage(let messageID) = payload.kind else {
            finish(with: fallback)
            return
        }
        guard snapshot.notifications, !account.muted else {
            // A push cannot be dropped without Apple's filtering entitlement: quietly.
            finish(with: .quiet(account))
            return
        }
        let deadline = Date().addingTimeInterval(Self.budget)
        let sources = snapshot.pictureSourceIDs
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            guard let (alert, item) = Self.read(messageID, account: account, sound: sound, deadline: deadline) else {
                finish(with: fallback)
                return
            }
            finish(with: alert, from: item.flatMap { Self.sender($0, sources: sources) })
        }
    }

    override func serviceExtensionTimeWillExpire() {
        let fallback = delivery.withLock { $0?.fallback }
        if let fallback { finish(with: fallback) }
    }

    /// The message the push named, as `PushAlert` words it, with the item it names (nil
    /// for a quiet one); nil when it could not be read. Blocks: run off the caller's thread.
    private static func read(_ messageID: String, account: PushSnapshot.Account, sound: Bool, deadline: Date) -> (PushAlert, PushItem?)? {
        guard let lock = PushLock.acquire(until: deadline.addingTimeInterval(-4)) else { return nil }
        defer { lock.release() }
        do {
            let peek = try PushPeek(config: OAuthConfig.bundled.engineConfig, secrets: KeychainSecretStore())
            let news = try peek.peekGraph(
                accountId: account.accountID, address: account.address, messageId: messageID,
                blocked: account.blocked, deadlineMs: Int64(deadline.addingTimeInterval(-2).timeIntervalSince1970 * 1000)
            )
            let alert = PushAlert.news(news, account: account, sound: sound)
            // Under the lock: the app's check holds this thread back (`PushOwnership`).
            if let id = alert.notificationID { NotificationLedger().record(id, at: Date()) }
            return (alert, alert.notificationID == nil ? nil : news.items.first)
        } catch {
            return nil
        }
    }

    /// The sender of `item` with the picture the app keeps of them, from the sources that
    /// are on; nil when it keeps none (or the mail failed its checks). Disk and Keychain.
    private static func sender(_ item: PushItem, sources: [AvatarSourceId]) -> SenderIntent.Sender? {
        guard !sources.isEmpty, item.authenticity != .fail, item.senderAddress.contains("@"),
              let folder = AppGroup.engineFolder
        else { return nil }
        let pictures = PushPictures(folder: folder.path(percentEncoded: false), secrets: KeychainSecretStore())
        guard let found = pictures.picture(
            address: item.senderAddress, authenticity: item.authenticity, pixels: UInt32(SenderIntent.pixels), sources: sources
        ), let picture = SenderIntent.picture(found.bytes) else { return nil }
        return SenderIntent.Sender(name: item.sender, address: item.senderAddress, picture: picture)
    }

    /// Hands iOS the notification, once: from `sender`, with their picture, when there is one.
    private func finish(with alert: PushAlert, from sender: SenderIntent.Sender? = nil) {
        guard let delivery = delivery.withLock({ current -> Delivery? in
            defer { current = nil }
            return current
        }) else { return }
        let content = (delivery.request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        content.title = alert.title
        content.subtitle = alert.subtitle
        content.body = alert.body
        if let group = alert.threadIdentifier { content.threadIdentifier = group }
        if let category = alert.category { content.categoryIdentifier = category }
        if let id = alert.notificationID {
            var info = content.userInfo
            info[NotificationID.userInfoKey] = id
            content.userInfo = info
        }
        content.sound = alert.sound ? delivery.sound : nil
        if alert.passive { content.interruptionLevel = .passive }
        guard let sender, let thread = alert.notificationID else {
            delivery.handler(content)
            return
        }
        Task {
            delivery.handler(await SenderIntent.content(content, from: sender, thread: thread))
        }
    }
}
