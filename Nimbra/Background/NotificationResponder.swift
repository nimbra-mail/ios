import UserNotifications

/// Takes the answers to Nimbra's notifications: Done, Mark as read and Delete (run in the
/// background, the app not opened), a tap (opens the thread in the Inbox), and shows banners while
/// Nimbra is in front, as the Mac does. Set as the center's delegate at launch, before the
/// app finishes launching, so an answer that starts the app is not lost.
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    private let app: AppModel
    private let notifier = SystemNotifier()

    init(app: AppModel) {
        self.app = app
    }

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        notifier.registerCategories(app.notificationStore.buttons)
    }

    // Both answers take iOS's completion handler and call it on the main actor. The `async`
    // forms end wherever their last `await` left them, a background thread, and iOS's
    // handler then updates the app's snapshot off the main thread: UIKit asserts and the
    // app is killed (a tap that wakes or starts Nimbra).

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let action = response.actionIdentifier
        // A push's notification carries its `acct:` id in userInfo; the app's own is its id.
        let id = NotificationID.of(identifier: request.identifier, userInfo: request.content.userInfo)
        // The thread's subject as the notification showed it (new mail: the subtitle; a
        // snooze back: the body), for a thread opened before it is listed.
        let content = request.content
        let subject = content.subtitle.isEmpty ? content.body : content.subtitle
        let delivered = request.identifier
        let done = MainThreadCompletion(completionHandler)
        Task { @MainActor [app] in
            await app.answerNotification(id: id, action: action, subject: subject, delivered: delivered)
            done.call()
        }
    }

    /// In front: a snooze coming back brings its thread back now; new mail shows as a
    /// banner, in the list and with its sound.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let id = notification.request.identifier
        let isSnooze = notification.request.trigger is UNCalendarNotificationTrigger
        let present = MainThreadCompletion(completionHandler)
        Task { @MainActor [app] in
            if isSnooze { await app.notificationShowed(id) }
            present.call([.banner, .list, .sound])
        }
    }
}

/// iOS's completion handler, carried to the main actor and called there (it is not marked
/// Sendable, but is only ever called once, on the main thread).
private nonisolated struct MainThreadCompletion<Value>: @unchecked Sendable {
    private let handler: (Value) -> Void

    init(_ handler: @escaping (Value) -> Void) {
        self.handler = handler
    }

    @MainActor func call(_ value: Value) {
        handler(value)
    }
}

nonisolated extension MainThreadCompletion where Value == Void {
    init(_ handler: @escaping () -> Void) {
        self.handler = { _ in handler() }
    }

    @MainActor func call() {
        handler(())
    }
}

extension AppModel {
    /// A snooze's exact return showed while Nimbra is in front: the thread comes back now.
    func notificationShowed(_ id: String) async {
        guard MailNotification.parse(id) != nil else { return }
        await wakeDueSnoozes()
    }
}
