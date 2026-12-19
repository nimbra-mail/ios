import Foundation
import Testing
@testable import Nimbra

/// The sun and the moon over Inbox zero (`Daylight`), as the Mac's (`daylight.rs`).
struct DaylightTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    private func at(_ hour: Int, _ minute: Int) -> (body: Daylight.Body, height: Double) {
        let date = calendar.date(from: DateComponents(year: 2026, month: 12, day: 19, hour: hour, minute: minute))!
        return Daylight.place(at: date, calendar: calendar)
    }

    @Test func theSunByDayAndTheMoonByNight() {
        #expect(at(6, 0).body == .sun)
        #expect(at(12, 0).body == .sun && abs(at(12, 0).height - 1) < 1e-9)
        #expect(at(17, 59).body == .sun)
        #expect(at(18, 0).body == .moon)
        #expect(at(0, 0).body == .moon && abs(at(0, 0).height - 1) < 1e-9)
        #expect(at(5, 59).body == .moon)
    }

    @Test func eachRisesFromTheHorizonAndSetsOnIt() {
        #expect(at(6, 0).height < 0.01)
        #expect(at(17, 59).height < 0.01)
        #expect(at(18, 0).height < 0.01)
        #expect(at(5, 59).height < 0.01)
        #expect(at(9, 0).height > 0.6 && at(9, 0).height < 0.8)
        // Climbing all morning, coming down all afternoon.
        #expect(at(8, 0).height < at(10, 0).height && at(14, 0).height > at(16, 0).height)
    }

    @Test func theStarsGoAsTheSunClimbs() {
        #expect(Daylight.stars(.moon, height: 0.3) == 1)
        #expect(Daylight.stars(.sun, height: 1) == 0)
        #expect(Daylight.stars(.sun, height: 0.2) > 0.7)
    }

    @Test func aRiseEndsInPlaceWithItsGlowSettled() {
        #expect(Daylight.up(0) == 0 && Daylight.glow(0) == 0)
        #expect(Daylight.up(1) == 1 && abs(Daylight.glow(1) - 1) < 1e-4)
        #expect(Daylight.up(-1) == 0 && Daylight.up(2) == 1)
        // Rising all the way, and its glow swelling past full on the way.
        let ups = stride(from: 0.0, through: 1, by: 0.05).map(Daylight.up)
        #expect(zip(ups, ups.dropFirst()).allSatisfy { $1 >= $0 })
        #expect(stride(from: 0.0, through: 1, by: 0.05).contains { Daylight.glow($0) > 1.1 })
    }

    @Test func theGlowFadesFromTheRimToNothing() {
        let stops = DaylightView.falloff(radius: 46, blur: 24)
        #expect(stops.first?.distance == 0 && stops.last?.strength == 0)
        #expect(zip(stops, stops.dropFirst()).allSatisfy { $1.distance > $0.distance && $1.strength <= $0.strength })
        #expect(stops.contains { $0.distance == 46 && $0.strength == 0.5 })
    }
}
