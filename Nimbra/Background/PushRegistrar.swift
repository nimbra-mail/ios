import Foundation
import NimbraCore
import UIKit

/// Asks iOS for the device's APNs token; it answers through `AppDelegate`. The tests use a
/// fake.
protocol RemoteRegistrar: AnyObject {
    func register()
}

final class SystemRemoteRegistrar: RemoteRegistrar {
    func register() {
        UIApplication.shared.registerForRemoteNotifications()
    }
}

/// Which APNs environment this build's token is for: the provisioning profile's
/// `aps-environment` (`development` is the sandbox). An App Store build has no profile in
/// it and is production; the simulator's tokens are the sandbox's.
nonisolated enum PushEnvironmentReader {
    static let current: PushEnvironment = {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision").flatMap { try? Data(contentsOf: $0) }
        #if targetEnvironment(simulator)
        return environment(profile: profile, fallback: .sandbox)
        #else
        return environment(profile: profile, fallback: .production)
        #endif
    }()

    /// The profile is a signed plist: its XML is read as text.
    static func environment(profile: Data?, fallback: PushEnvironment) -> PushEnvironment {
        guard let profile else { return fallback }
        let text = String(decoding: profile, as: UTF8.self)
        guard let key = text.range(of: "<key>aps-environment</key>"),
              let open = text.range(of: "<string>", range: key.upperBound..<text.endIndex),
              let close = text.range(of: "</string>", range: open.upperBound..<text.endIndex) else { return fallback }
        return text[open.upperBound..<close.lowerBound] == "development" ? .sandbox : .production
    }
}
