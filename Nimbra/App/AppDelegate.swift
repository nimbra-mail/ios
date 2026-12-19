import UIKit

/// What only an app delegate hears: the APNs token, and the silent pushes (a Gmail change,
/// a renew request) that wake the app. Hands them to the app model (`AppModel+Push`).
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Set by `NimbraApp` when it makes the model, or made on demand when a push wakes the app.
    var app: AppModel?

    func ensureApp() -> AppModel {
        if let app { return app }
        let model = NimbraApp.makeModel()
        app = model
        return model
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        let app = ensureApp()
        Task { await app.pushTokenArrived(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        // No token (the simulator without APNs, no network): the background refresh goes on.
    }

    func application(
        _ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]
    ) async -> UIBackgroundFetchResult {
        let app = ensureApp()
        guard let payload = PushPayload(userInfo: userInfo) else {
            PushLog.logger.notice("push: not a Nimbra payload")
            return .noData
        }
        PushLog.logger.notice("push: arrived")
        let changed = await app.pushArrived(payload)
        PushLog.logger.notice("push: handled, changed \(changed, privacy: .public)")
        return changed ? .newData : .noData
    }
}
