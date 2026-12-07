import Foundation
import Synchronization
import Testing
@testable import Nimbra

/// Anonymous usage counts, as on the Mac: one event per open, carrying nothing more than the
/// app and system versions and whether it is the day's first; none when off or not built in.
struct UsageCountsTests {
    private final class Sent: Sendable {
        let requests = Mutex<[URLRequest]>([])
        var all: [URLRequest] { requests.withLock { $0 } }
    }

    private final class Today: Sendable {
        let date = Mutex(Date(timeIntervalSince1970: 1_800_000_000))
        func next() { date.withLock { $0 = $0.addingTimeInterval(86_400) } }
    }

    private func counts(key: String? = "phc_test", at day: Today = Today(), sent: Sent) -> UsageCounts {
        let defaults = UserDefaults(suiteName: "usage-\(UUID().uuidString)")!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        var counts = UsageCounts(key: key, defaults: defaults, appVersion: "0.1.0")
        counts.calendar = calendar
        counts.now = { day.date.withLock { $0 } }
        counts.send = { request in sent.requests.withLock { $0.append(request) } }
        return counts
    }

    private static func json(_ request: URLRequest) throws -> [String: Any] {
        let body = try #require(request.httpBody)
        return try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
    }

    @Test func anOpenSendsOneEventWithNothingMore() async throws {
        let sent = Sent()
        let day = Today()
        let counts = counts(at: day, sent: sent)
        await counts.opened(osVersion: "26")

        let request = try #require(sent.all.first)
        #expect(request.url?.absoluteString == "https://eu.i.posthog.com/i/v0/e/")
        #expect(request.httpMethod == "POST")
        let event = try Self.json(request)
        #expect(Set(event.keys) == ["api_key", "event", "distinct_id", "properties"])
        #expect(event["api_key"] as? String == "phc_test")
        #expect(event["event"] as? String == "app_opened")
        let id = try #require(event["distinct_id"] as? String)
        #expect(id.count == 32)
        let properties = try #require(event["properties"] as? [String: Any])
        #expect(Set(properties.keys) == ["$process_person_profile", "$geoip_disable", "first_today", "app_version", "os", "os_version"])
        #expect(properties["$process_person_profile"] as? Bool == false)
        #expect(properties["$geoip_disable"] as? Bool == true)
        #expect(properties["first_today"] as? Bool == true)
        #expect(properties["app_version"] as? String == "0.1.0")
        #expect(properties["os"] as? String == "ios")
        #expect(properties["os_version"] as? String == "26")

        // A new random id every time: two opens cannot be linked.
        await counts.opened(osVersion: "26")
        #expect(try Self.json(sent.all[1])["distinct_id"] as? String != id)
    }

    @Test func onlyTheDaysFirstOpenIsMarkedFirst() async throws {
        let sent = Sent()
        let day = Today()
        let counts = counts(at: day, sent: sent)
        await counts.opened(osVersion: "26")
        await counts.opened(osVersion: "26")
        day.next()
        await counts.opened(osVersion: "26")
        let firsts = try sent.all.map { try #require(Self.json($0)["properties"] as? [String: Any])["first_today"] as? Bool }
        #expect(firsts == [true, false, true])
    }

    @Test func nothingIsSentWhenOffOrNotBuiltIn() async {
        let sent = Sent()
        let day = Today()
        let off = counts(at: day, sent: sent)
        off.defaults.set(false, forKey: UsageCounts.onKey)
        #expect(!off.isOn)
        await off.opened(osVersion: "26")
        await counts(key: nil, at: day, sent: sent).opened(osVersion: "26")
        await counts(key: "", at: day, sent: sent).opened(osVersion: "26")
        await counts(key: "$(NIMBRA_POSTHOG_KEY)", at: day, sent: sent).opened(osVersion: "26")
        #expect(sent.all.isEmpty)
    }

    @Test func countingIsOnUntilTurnedOff() {
        let counts = counts(sent: Sent())
        #expect(counts.isOn)
    }

    @Test func debugBuildsAndTestRunsHaveNoKey() {
        #expect(UsageCounts.live().key == nil)
    }
}
