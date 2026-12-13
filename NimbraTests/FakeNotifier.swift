import Foundation
@testable import Nimbra

/// A notification center that records: what showed, what waits for its time, the badge,
/// and the permission asked for.
final class FakeNotifier: Notifier {
    var status = NotificationPermission.notAsked
    /// What the system's prompt answers.
    var allows = true
    private(set) var requests = 0
    /// Shown now, in order.
    private(set) var shown: [MailNotification] = []
    /// Scheduled for their time, by id.
    var pending: [String: MailNotification] = [:]
    /// In Notification Center.
    var delivered: Set<String> = []
    /// The `acct:` ids of delivered pushes, by their APNs identifier.
    var pushed: [String: String] = [:]
    /// Delivered snoozes' returns.
    var returns: Set<String> = []
    /// When each delivered one showed (the distant past when not set).
    var shownAt: [String: Date] = [:]
    /// Delivered notifications of mail filed outside the inbox.
    var elsewhere: Set<String> = []
    private(set) var badge: Int?

    func permission() async -> NotificationPermission { status }

    func requestPermission() async -> Bool {
        requests += 1
        status = allows ? .allowed : .denied
        return allows
    }

    func post(_ notification: MailNotification) async {
        if notification.fireDate == nil {
            pending[notification.id] = nil
            shown.append(notification)
            delivered.insert(notification.id)
            if notification.elsewhere { elsewhere.insert(notification.id) } else { elsewhere.remove(notification.id) }
        } else {
            pending[notification.id] = notification
        }
    }

    func pendingIDs() async -> [String] { Array(pending.keys) }
    func delivered() async -> [DeliveredNotification] {
        delivered.map { DeliveredNotification(identifier: $0, id: pushed[$0] ?? $0, date: shownAt[$0] ?? .distantPast, isReturn: returns.contains($0), isElsewhere: elsewhere.contains($0)) }
    }

    func withdraw(pending ids: [String], delivered gone: [String]) {
        for id in ids { pending[id] = nil }
        delivered.subtract(gone)
    }

    func setBadge(_ count: Int) async { badge = count }

    /// The buttons last registered (`setButtons`), nil until then.
    private(set) var buttons: [NotificationButton]?

    func setButtons(_ buttons: [NotificationButton]) { self.buttons = buttons }
}

final class FakeRefreshScheduler: RefreshScheduler {
    private(set) var asked: [Date] = []
    func schedule(at date: Date) { asked.append(date) }
}

final class FakeRemoteRegistrar: RemoteRegistrar {
    private(set) var asked = 0
    func register() { asked += 1 }
}
