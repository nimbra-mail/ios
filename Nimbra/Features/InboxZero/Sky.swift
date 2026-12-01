import Foundation

/// The night over Inbox zero, as on the Mac (`sky.rs`): now and then a star falls, and
/// the artwork's stars glint one at a time. Both follow the sky's seconds alone, from fixed
/// random numbers, so every night is the same and the tests can follow it.
nonisolated struct Sky: Sendable {
    /// How long a falling star takes to cross, in seconds.
    static let fall: Double = 1.1
    /// How far it goes, and its longest tail, in points.
    static let travel: Double = 260
    static let tail: Double = 120
    /// The first comes soon after the sky is up, so it is seen.
    static let first: Double = 3.5
    /// How long a star glints, in seconds.
    static let glint: Double = 1.4

    /// A falling star: when it started, where (as shares of the night's width and height),
    /// and which way it goes (a unit vector, always downwards).
    struct Fall: Equatable, Sendable {
        var start: Double
        var x: Double
        var y: Double
        var dx: Double
        var dy: Double
    }

    /// A falling star's head and tail at one moment, from where it started (points).
    struct Streak: Equatable, Sendable {
        var head: CGPoint
        var tailEnd: CGPoint
        /// 0 to 1: fading in at first and out at the end.
        var opacity: Double
    }

    /// One of the artwork's stars glinting: which (an index in `stars`) and how bright
    /// now (0 to 1, up and down again).
    struct Glint: Equatable, Sendable {
        var star: Int
        var strength: Double
    }

    /// The star falling at `time`, if one is.
    func fall(at time: Double) -> Fall? {
        var random = Random(seed: 0x2545_F491)
        var next = Self.first
        while next <= time {
            let x = 0.15 + random.next() * 0.7
            let y = 0.03 + random.next() * 0.2
            // 18 to 38 degrees below level, away from the nearer side.
            let angle = (18 + random.next() * 20) * .pi / 180
            let side: Double = x < 0.5 ? 1 : -1
            let fall = Fall(start: next, x: x, y: y, dx: side * cos(angle), dy: sin(angle))
            next += 8 + random.next() * 14
            if time < fall.start + Self.fall { return fall }
        }
        return nil
    }

    /// The falling star's streak at `time`, from where it started.
    func streak(at time: Double) -> (Fall, Streak)? {
        guard let fall = fall(at: time) else { return nil }
        let age = min(max((time - fall.start) / Self.fall, 0), 1)
        // Quick, then slowing a little as it burns out.
        let gone = 1 - (1 - age) * (1 - age)
        let head = Self.travel * gone
        let tail = min(head, Self.tail * (1 - 0.4 * age))
        let opacity = min(age / 0.12, 1) * min((1 - age) / 0.35, 1)
        return (fall, Streak(
            head: CGPoint(x: fall.dx * head, y: fall.dy * head),
            tailEnd: CGPoint(x: fall.dx * (head - tail), y: fall.dy * (head - tail)),
            opacity: opacity
        ))
    }

    /// The stars glinting at `time`: a new one every 1 to 3 seconds, never two at once
    /// on the same star.
    func glints(at time: Double) -> [Glint] {
        var random = Random(seed: 0x9E37_79B9)
        var start = 1.0
        var glints: [Glint] = []
        while start <= time {
            let star = Int(random.next() * Double(Self.stars.count)) % Self.stars.count
            let age = (time - start) / Self.glint
            if age < 1, !glints.contains(where: { $0.star == star }) {
                glints.append(Glint(star: star, strength: sin(age * .pi)))
            }
            start += 1 + random.next() * 2
        }
        return glints
    }

    /// The artwork's stars (`aurora`), as shares of its width and height.
    static let stars: [SIMD2<Double>] = [
        SIMD2(0.4407, 0.0031),
        SIMD2(0.8186, 0.0031),
        SIMD2(0.3633, 0.0109),
        SIMD2(0.5045, 0.0271),
        SIMD2(0.3957, 0.0279),
        SIMD2(0.1772, 0.0287),
        SIMD2(0.7661, 0.0295),
        SIMD2(0.4590, 0.0310),
        SIMD2(0.5424, 0.0403),
        SIMD2(0.4454, 0.0419),
        SIMD2(0.3816, 0.0535),
        SIMD2(0.2466, 0.0574),
        SIMD2(0.3999, 0.0798),
        SIMD2(0.7581, 0.0798),
        SIMD2(0.5973, 0.0930),
        SIMD2(0.1875, 0.0969),
        SIMD2(0.4379, 0.0984),
        SIMD2(0.1683, 0.1124),
        SIMD2(0.6667, 0.1171),
        SIMD2(0.2114, 0.1395),
        SIMD2(0.3779, 0.1519),
        SIMD2(0.8387, 0.1543),
        SIMD2(0.3075, 0.1566),
        SIMD2(0.7361, 0.1566),
        SIMD2(0.7679, 0.1636),
        SIMD2(0.2049, 0.1729),
        SIMD2(0.4144, 0.1868),
        SIMD2(0.2616, 0.1946),
        SIMD2(0.7600, 0.2039),
        SIMD2(0.8420, 0.2202),
        SIMD2(0.5354, 0.2326),
        SIMD2(0.4388, 0.2364),
        SIMD2(0.4257, 0.2380),
        SIMD2(0.2593, 0.2450),
        SIMD2(0.3165, 0.2574),
        SIMD2(0.7515, 0.2589),
        SIMD2(0.4318, 0.2628),
        SIMD2(0.6418, 0.2729),
        SIMD2(0.7309, 0.2922),
        SIMD2(0.6864, 0.2977),
        SIMD2(0.8261, 0.3070),
        SIMD2(0.7046, 0.3109),
        SIMD2(0.7051, 0.3109),
        SIMD2(0.4993, 0.3140),
        SIMD2(0.1861, 0.3256),
        SIMD2(0.4613, 0.3318),
        SIMD2(0.2039, 0.3372),
    ]
}

/// xorshift, as the Mac's sky: fixed, so every night is the same.
nonisolated private struct Random {
    var seed: UInt32

    mutating func next() -> Double {
        seed ^= seed << 13
        seed ^= seed >> 17
        seed ^= seed << 5
        return Double(seed % 10_000) / 10_000
    }
}
