import Foundation
import Network
import Synchronization

/// Whether the device has a usable network, from iOS's own monitor (`NWPathMonitor`).
nonisolated enum NetworkPath {
    /// Returns once the device has a usable network: at once when it has one, else when
    /// it comes back, or when the task is cancelled.
    static func available() async {
        let wait = Wait()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                wait.start(continuation)
            }
        } onCancel: {
            wait.finish()
        }
    }

    /// One wait: the monitor, and the continuation resumed exactly once (online, or
    /// cancelled).
    private final class Wait: Sendable {
        private let monitor = NWPathMonitor()
        private let continuation = Mutex<CheckedContinuation<Void, Never>?>(nil)
        private let done = Mutex(false)

        func start(_ resume: CheckedContinuation<Void, Never>) {
            let cancelled = done.withLock { finished -> Bool in
                if !finished { continuation.withLock { $0 = resume } }
                return finished
            }
            if cancelled { resume.resume(); return }
            monitor.pathUpdateHandler = { [weak self] path in
                if path.status == .satisfied { self?.finish() }
            }
            monitor.start(queue: DispatchQueue(label: "com.riangle.nimbra.network-path"))
        }

        func finish() {
            let resume = done.withLock { finished -> CheckedContinuation<Void, Never>? in
                guard !finished else { return nil }
                finished = true
                return continuation.withLock { taken in
                    defer { taken = nil }
                    return taken
                }
            }
            monitor.cancel()
            resume?.resume()
        }
    }
}
