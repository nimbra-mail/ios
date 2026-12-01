import Foundation

/// An exclusive lock on `push.lock` in the App Group's folder, so two pushes read new mail
/// (and renew a sign-in) one at a time, never side by side. Taken for as long as a peek
/// runs and released before the notification is handed back: a lock held in a shared
/// folder while iOS suspends the process gets it killed.
nonisolated final class PushLock: @unchecked Sendable {
    private let descriptor: Int32

    private init(descriptor: Int32) {
        self.descriptor = descriptor
    }

    /// Waits for the lock until `deadline`. Nil without the App Group or when it stays
    /// taken.
    static func acquire(until deadline: Date) -> PushLock? {
        guard let url = AppGroup.container?.appending(path: "push.lock") else { return nil }
        let descriptor = open(url.path(percentEncoded: false), O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        while flock(descriptor, LOCK_EX | LOCK_NB) != 0 {
            guard Date() < deadline else {
                close(descriptor)
                return nil
            }
            usleep(100_000)
        }
        return PushLock(descriptor: descriptor)
    }

    func release() {
        flock(descriptor, LOCK_UN)
        close(descriptor)
    }
}
