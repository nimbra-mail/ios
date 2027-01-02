import SwiftUI

/// An avatar's colors, the same six the desktop app uses.
nonisolated enum Tone: CaseIterable, Hashable, Sendable {
    case violet, rose, amber, mint, sky, graphite

    /// Light at the top left, deep at the bottom right.
    var gradient: LinearGradient { Self.gradient(stops.top, stops.bottom) }

    /// Its two colours, light then deep.
    var stops: (top: UInt32, bottom: UInt32) {
        switch self {
        case .violet: (0x9B8CFF, 0x5B47E0)
        case .rose: (0xFF9CC8, 0xE0457F)
        case .amber: (0xFFD08A, 0xF07D2E)
        case .mint: (0x8BF0C7, 0x16A979)
        case .sky: (0x9DD8FF, 0x2F7FE0)
        case .graphite: (0x6D6C78, 0x2A2A33)
        }
    }

    private static func gradient(_ top: UInt32, _ bottom: UInt32) -> LinearGradient {
        LinearGradient(colors: [Color(hex: top), Color(hex: bottom)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// The gradient for a colour picked behind someone's initials (`#rrggbb`); nil when it
    /// is not one.
    static func gradient(picked hex: String) -> LinearGradient? {
        stops(picked: hex).map { gradient($0.top, $0.bottom) }
    }

    /// Its two colours, as the tones run: a pale tint at the top left, and at the bottom
    /// right the colour deeper and as vivid, so the initials read on a light colour too.
    static func stops(picked hex: String) -> (top: UInt32, bottom: UInt32)? {
        guard hex.count == 7, hex.hasPrefix("#"), let rgb = UInt32(hex.dropFirst(), radix: 16) else { return nil }
        let parts = [16, 8, 0].map { Double((rgb >> UInt32($0)) & 0xFF) / 255 }
        return (packed(parts.map { $0 + (1 - $0) * 0.4 }), packed(deeper(parts)))
    }

    /// Darker by a tenth of its lightness and more saturated toward its own hue.
    private static func deeper(_ parts: [Double]) -> [Double] {
        let (red, green, blue) = (parts[0], parts[1], parts[2])
        let high = max(red, green, blue), low = min(red, green, blue)
        let range = high - low
        let lightness = (high + low) / 2
        var hue = 0.0
        var saturation = 0.0
        if range > 0 {
            saturation = range / (1 - abs(2 * lightness - 1))
            if high == red {
                hue = (green - blue) / range
            } else if high == green {
                hue = (blue - red) / range + 2
            } else {
                hue = (red - green) / range + 4
            }
            if hue < 0 { hue += 6 }
        }
        saturation = min(1, saturation + 0.2)
        let deep = max(0, lightness - 0.1)
        let chroma = saturation * min(deep, 1 - deep)
        return [0.0, 8.0, 4.0].map { offset in
            let turn = (offset + hue * 2).truncatingRemainder(dividingBy: 12)
            return deep - chroma * max(-1, min(turn - 3, 9 - turn, 1))
        }
    }

    private static func packed(_ parts: [Double]) -> UInt32 {
        parts.reduce(0) { sum, part in
            let byte = UInt32((min(max(part, 0), 1) * 255).rounded())
            return sum << 8 | byte
        }
    }

    /// The same tone for the same name, every time.
    static func `for`(_ name: String) -> Tone {
        let sum = name.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return allCases[sum % allCases.count]
    }
}

private extension Color {
    nonisolated init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}
