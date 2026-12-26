import Foundation
import NimbraCore
import Synchronization

/// A scan of a computer's code, answered as `FakeEngine.State.phoneSetup` says.
nonisolated final class FakePhoneSetup: PhoneSetupProtocol {
    private let engine: FakeEngine
    private let cancelled = Atomic(false)

    init(engine: FakeEngine) {
        self.engine = engine
    }

    func receive(code: String, deviceName: String) throws -> Data {
        engine.state.withLock { $0.scans.append("\(code) \(deviceName)") }
        while !cancelled.load(ordering: .relaxed) {
            if let answer = engine.state.withLock({ $0.phoneSetup }) { return try answer.get() }
            Thread.sleep(forTimeInterval: 0.005)
        }
        throw PhoneSetupError.Cancelled
    }

    func cancel() { cancelled.store(true, ordering: .relaxed) }
}
