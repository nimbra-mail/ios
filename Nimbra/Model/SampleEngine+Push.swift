import Foundation
import NimbraCore

/// The sample mail has no push: its accounts are not real, so nothing is registered and
/// each stays on the background refresh.
nonisolated extension SampleEngine {
    func registerPushDevice(server: PushServer, apnsToken: String, environment: PushEnvironment, gmailMode: GmailPushMode) throws {}

    func enablePush(accountId: String, target: PushTarget, existing: PushRegistration?) throws -> PushRegistration {
        throw NimbraError.Unsupported
    }

    func renewPush(accountId: String, target: PushTarget, registration: PushRegistration) throws -> PushRegistration {
        throw NimbraError.Unsupported
    }

    func disablePush(accountId: String, server: PushServer, registration: PushRegistration) throws {}
}
