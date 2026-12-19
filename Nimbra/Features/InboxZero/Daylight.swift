import Foundation

/// The sun or the moon over Inbox zero, where the clock puts it, as on the Mac
/// (`daylight.rs`): the sun from six in the morning to six in the evening, the moon through
/// the night, each rising from the horizon, highest halfway through, and setting on it
/// again. Fixed hours, so no place is needed to work it out. Each time Inbox zero comes up,
/// it rises into its place.
nonisolated enum Daylight {
    /// When the sun comes up and goes down, in hours of the local day.
    static let sunrise: Double = 6
    static let sunset: Double = 18
    /// How long it takes to rise into its place, in seconds.
    static let rise: Double = 1.8
    /// How long the clock takes to fade in or out, in seconds.
    static let clockFade: Double = 0.2

    enum Body: Equatable, Sendable {
        case sun
        case moon
    }

    /// Which one is up at `date`, and how high: 0 on the horizon, 1 at its highest.
    static func place(at date: Date, calendar: Calendar = .current) -> (body: Body, height: Double) {
        let time = calendar.dateComponents([.hour, .minute, .second], from: date)
        let hours = Double(time.hour ?? 0) + Double(time.minute ?? 0) / 60 + Double(time.second ?? 0) / 3600
        let day = (sunrise..<sunset).contains(hours)
        let (body, up, length) = day
            ? (Body.sun, sunrise, sunset - sunrise)
            : (Body.moon, sunset, 24 - (sunset - sunrise))
        var since = (hours - up).truncatingRemainder(dividingBy: 24)
        if since < 0 { since += 24 }
        return (body, min(max(sin(.pi * since / length), 0), 1))
    }

    /// How much of the night shows: all of it under the moon, fading out as the sun climbs.
    static func stars(_ body: Body, height: Double) -> Double {
        body == .moon ? 1 : 1 - height
    }

    /// How far up it is at `progress` (0 to 1 through its rise), 0 under the horizon to 1 in
    /// its place: quick at first, then slowing gently into place.
    static func up(_ progress: Double) -> Double {
        1 - pow(1 - clamp(progress), 5)
    }

    /// How bright its glow is at `progress`: it swells a little past full as it arrives,
    /// then settles.
    static func glow(_ progress: Double) -> Double {
        let p = clamp((clamp(progress) - 0.15) / 0.85)
        let ease = 1 - pow(1 - p, 3)
        return ease * (1 + 0.35 * sin(.pi * p))
    }

    private static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }
}
