import Foundation
import NimbraCore

/// The sample's scan: no computer answers.
nonisolated final class SamplePhoneSetup: PhoneSetupProtocol {
    func receive(code: String, deviceName: String) throws -> Data { throw PhoneSetupError.NotFound }
    func cancel() {}
}
