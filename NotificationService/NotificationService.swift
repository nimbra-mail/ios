import Foundation
import NimbraCore
import Synchronization
import UserNotifications

/// Fills in a Microsoft push's "New message" with the message itself: sender, subject and
/// the first words, with the app's thread id, actions and group, so it reads and answers
/// as the app's own notification and a tap opens the thread.
///
/// It opens no engine, store or settings of the app's: only `PushPeek` over the sign-ins
/// in the shared Keychain, and `PushSnapshot` (which account a hint names, its address,
/// blocked senders, switch, and the sound). When the message cannot be read in time it
/// says "New message" from the account; when iOS is about to stop it, the same.
nonisolated final class NotificationService: UNNotificationServiceExtension, @unchecked Sendable {
    private let delivery = Mutex<Delivery?>(nil)

    /// The handler iOS gave, called once, with what to show if the work does not finish.
    private struct Delivery: @unchecked Sendable {
        let handler: (UNNotificationContent) -> Void
        let request: UNNotificationRequest
        var fallback: PushAlert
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
        delivery.withLock { $0 = Delivery(handler: contentHandler, request: request, fallback: fallback) }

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
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            finish(with: Self.read(messageID, account: account, sound: sound, deadline: deadline) ?? fallback)
        }
    }

    override func serviceExtensionTimeWillExpire() {
        let fallback = delivery.withLock { $0?.fallback }
        if let fallback { finish(with: fallback) }
    }

    /// The message the push named, as `PushAlert` words it; nil when it could not be read.
    /// Blocks: run off the caller's thread.
    private static func read(_ messageID: String, account: PushSnapshot.Account, sound: Bool, deadline: Date) -> PushAlert? {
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
            return alert
        } catch {
            return nil
        }
    }

    /// Hands iOS the notification, once.
    private func finish(with alert: PushAlert) {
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
        content.sound = alert.sound ? UNNotificationSound(named: UNNotificationSoundName("mail.caf")) : nil
        if alert.passive { content.interruptionLevel = .passive }
        delivery.handler(content)
    }
}
