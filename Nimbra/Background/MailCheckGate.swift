import Foundation

/// Serializes notification checks so every request reads the cursor left by the preceding
/// check. A cancelled request gives up its place without stopping an active check.
@MainActor
final class MailCheckGate {
    private(set) var isHeld = false
    private var waiting: [(id: UUID, continuation: CheckedContinuation<Bool, Never>)] = []

    func acquire(within timeout: Duration? = nil) async -> Bool {
        guard !Task.isCancelled else { return false }
        if !isHeld {
            isHeld = true
            return true
        }
        let id = UUID()
        let timer = timeout.map { duration in
            Task {
                do { try await Task.sleep(for: duration) } catch { return }
                cancel(id)
            }
        }
        defer { timer?.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(returning: false)
                } else {
                    waiting.append((id, continuation))
                }
            }
        } onCancel: {
            Task { @MainActor in self.cancel(id) }
        }
    }

    func release() {
        if waiting.isEmpty {
            isHeld = false
        } else {
            waiting.removeFirst().continuation.resume(returning: true)
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiting.firstIndex(where: { $0.id == id }) else { return }
        waiting.remove(at: index).continuation.resume(returning: false)
    }
}
