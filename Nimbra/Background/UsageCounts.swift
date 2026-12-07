import Foundation

/// Anonymous usage counts, as on the Mac (the desktop app's `src/usage.rs`): how many iPhones
/// and iPads open Nimbra each day, and how often it is opened.
///
/// Each time Nimbra comes to the front (an iOS app is rarely launched anew, so coming back
/// counts as opening it), it sends one event to PostHog (EU) with the app's version, the
/// system (`ios`, on an iPad too, as the Mac's are `macos`, `windows` and `linux`) and its
/// major version (`26`), and whether this is the first
/// open on this device today. Nothing else: no ID that lasts beyond the one event, no
/// address, nothing about accounts or mail. The event's `distinct_id` is random every time
/// and PostHog keeps no person profile for it, so two opens cannot be linked. Daily users
/// are the events marked `first_today`; opens are all of them.
///
/// Only builds made with `NIMBRA_POSTHOG_KEY` set send anything (Info.plist's
/// `NimbraPostHogKey`), and never debug builds, test runs or when Settings › Privacy &
/// Security › Anonymous usage counts is off.
nonisolated struct UsageCounts: Sendable {
    /// PostHog's capture endpoint for the EU region.
    static let endpoint = URL(string: "https://eu.i.posthog.com/i/v0/e/")!
    /// Settings › Privacy & Security › Anonymous usage counts: on unless turned off.
    static let onKey = "usageCounts"
    /// The day of the last open (`yyyy-MM-dd`, local), kept on the device and never sent.
    static let lastOpenedKey = "usageLastOpened"

    /// The project's write-only key; nil sends nothing.
    let key: String?
    /// Thread-safe, as Apple documents it, though not marked Sendable.
    nonisolated(unsafe) let defaults: UserDefaults
    let appVersion: String
    var now: @Sendable () -> Date = { Date() }
    var calendar = Calendar.current
    /// Best effort: offline or refused, the open is simply not counted.
    var send: @Sendable (URLRequest) async -> Void = { request in
        _ = try? await URLSession(configuration: .ephemeral).data(for: request)
    }

    /// This build's: the key from Info.plist, none in debug builds and test runs.
    static func live() -> UsageCounts {
        var key: String?
        #if !DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            key = Bundle.main.object(forInfoDictionaryKey: "NimbraPostHogKey") as? String
        }
        #endif
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return UsageCounts(key: key, defaults: .standard, appVersion: version)
    }

    /// Whether counting is on (Settings › Privacy & Security).
    var isOn: Bool { defaults.object(forKey: Self.onKey) as? Bool ?? true }

    /// The system, as the events name it: the Mac's are `macos`, `windows` and `linux`.
    static let os = "ios"

    /// Counts this open. Does nothing when counting is off or not built in.
    func opened(osVersion: String) async {
        guard let key = key?.trimmingCharacters(in: .whitespaces), key.hasPrefix("phc_"), isOn else { return }
        let event = Event(key: key, distinctID: Self.randomID(), firstToday: firstToday(), appVersion: appVersion, os: Self.os, osVersion: osVersion)
        guard let body = try? JSONEncoder().encode(event) else { return }
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 5)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        await send(request)
    }

    /// Whether this is the first open today on this device, noting today as seen.
    func firstToday() -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day], from: now())
        let today = String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        guard defaults.string(forKey: Self.lastOpenedKey) != today else { return false }
        defaults.set(today, forKey: Self.lastOpenedKey)
        return true
    }

    /// 16 random bytes as hex, new for every event.
    private static func randomID() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<16).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &generator)) }.joined()
    }

    /// The event sent, and all of it.
    struct Event: Encodable, Equatable {
        let key: String
        let distinctID: String
        let firstToday: Bool
        let appVersion: String
        let os: String
        let osVersion: String

        private enum CodingKeys: String, CodingKey {
            case key = "api_key", event, distinctID = "distinct_id", properties
        }

        private enum PropertyKeys: String, CodingKey {
            case processPersonProfile = "$process_person_profile", geoipDisable = "$geoip_disable"
            case firstToday = "first_today", appVersion = "app_version", os, osVersion = "os_version"
        }

        func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(key, forKey: .key)
            try container.encode("app_opened", forKey: .event)
            try container.encode(distinctID, forKey: .distinctID)
            var properties = container.nestedContainer(keyedBy: PropertyKeys.self, forKey: .properties)
            try properties.encode(false, forKey: .processPersonProfile)
            try properties.encode(true, forKey: .geoipDisable)
            try properties.encode(firstToday, forKey: .firstToday)
            try properties.encode(appVersion, forKey: .appVersion)
            try properties.encode(os, forKey: .os)
            try properties.encode(osVersion, forKey: .osVersion)
        }
    }
}
