import Synchronization
import UIKit

/// Ends a UIKit background task exactly once, whether finished or expired by iOS.
nonisolated final class BackgroundTaskToken: Sendable {
    private let id = Mutex(UIBackgroundTaskIdentifier.invalid)

    @MainActor
    init(name: String) {
        let task = UIApplication.shared.beginBackgroundTask(withName: name) { [self] in
            end()
        }
        id.withLock { $0 = task }
    }

    func end() {
        let task = id.withLock { current -> UIBackgroundTaskIdentifier in
            defer { current = .invalid }
            return current
        }
        guard task != .invalid else { return }
        MainActor.assumeIsolated {
            UIApplication.shared.endBackgroundTask(task)
        }
    }
}
