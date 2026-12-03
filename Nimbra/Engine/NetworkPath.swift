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

    /// Whether the device has a usable network, each time iOS says it changed (the first
    /// at once), until the task is cancelled.
    static func updates() -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in continuation.yield(path.status == .satisfied) }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "com.riangle.nimbra.network-updates"))
        }
    }

    /// Brings the network up for the engine, whose plain sockets do not: while the iPhone
    /// is locked, iOS lets Wi-Fi and the cellular radio rest, and only its own networking
    /// (this framework, `URLSession`) wakes them; a socket opened before then fails at once.
    /// Opens a TCP connection to each of `hosts` (port 443, no data sent) and returns once
    /// one is up or `timeout` passes, closing them all. Whether one came up.
    @discardableResult
    static func wake(_ hosts: [String], timeout: Duration = .seconds(8)) async -> Bool {
        guard !hosts.isEmpty else { return false }
        let queue = DispatchQueue(label: "com.riangle.nimbra.network-wake")
        let connections = hosts.map { NWConnection(host: NWEndpoint.Host($0), port: 443, using: .tcp) }
        defer { connections.forEach { $0.cancel() } }
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                try? await Task.sleep(for: timeout)
                return false
            }
            for connection in connections {
                group.addTask { await ready(connection, on: queue) }
            }
            var up = false
            for await result in group {
                if result { up = true; break }
            }
            group.cancelAll()
            connections.forEach { $0.cancel() }
            return up
        }
    }

    /// Whether `connection` gets ready: false when it fails or is cancelled.
    private static func ready(_ connection: NWConnection, on queue: DispatchQueue) async -> Bool {
        let once = Once()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
                connection.stateUpdateHandler = { state in
                    let answer: Bool? = switch state {
                    case .ready: true
                    case .failed, .cancelled: false
                    default: nil
                    }
                    guard let answer, once.first() else { return }
                    continuation.resume(returning: answer)
                }
                connection.start(queue: queue)
            }
        } onCancel: {
            connection.cancel()
        }
    }

    /// True the first time only.
    private final class Once: Sendable {
        private let done = Mutex(false)

        func first() -> Bool {
            done.withLock { done in
                defer { done = true }
                return !done
            }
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
