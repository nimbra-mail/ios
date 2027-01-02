import SwiftUI
import WidgetKit

/// The app's Inbox Zero sky, as the Mac's widgets have it. iOS leaves it out where it draws the
/// widget in one colour.
struct WidgetSky: View {
    var body: some View {
        ZStack {
            Color(hex: "#0a0912")
            glow("#6b4dff", 0.9, .bottomLeading, .topTrailing, 0.62)
            glow("#ffa94d", 0.35, .bottomTrailing, .topLeading, 0.5)
            glow("#ff4fa0", 0.55, .bottom, .top, 0.42)
            glow("#3fa9ff", 0.22, .bottomTrailing, .topLeading, 0.4)
        }
    }

    private func glow(_ hex: String, _ strength: Double, _ from: UnitPoint, _ to: UnitPoint, _ reach: Double) -> LinearGradient {
        let color = Color(hex: hex) ?? .clear
        return LinearGradient(
            stops: [.init(color: color.opacity(strength), location: 0), .init(color: color.opacity(0), location: reach)],
            startPoint: from, endPoint: to
        )
    }
}

/// The sun on its way over the horizon at this time of day, or the moon at night, as over the
/// app's Inbox Zero.
struct WidgetDay: View {
    let now: Date
    private static let sunrise = 6.0
    private static let sunset = 18.0

    var body: some View {
        GeometryReader { space in
            let ground = space.size.height * 0.56
            let time = Calendar.current.dateComponents([.hour, .minute], from: now)
            let hours = Double(time.hour ?? 12) + Double(time.minute ?? 0) / 60
            let isDay = (Self.sunrise..<Self.sunset).contains(hours)
            let gone = (hours - (isDay ? Self.sunrise : Self.sunset) + 24).truncatingRemainder(dividingBy: 24) / 12
            Path { path in
                path.move(to: place(0, space.size.width, ground))
                for step in 1...40 { path.addLine(to: place(Double(step) / 40, space.size.width, ground)) }
            }
            .stroke(.white.opacity(0.38), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [1, 5]))
            Rectangle()
                .fill(.white.opacity(0.45))
                .frame(height: 1)
                .offset(y: ground)
            WidgetSun(size: 36, isMoon: !isDay)
                .position(place(gone, space.size.width, ground))
        }
        .accessibilityHidden(true)
    }

    /// Where it is, `gone` of the way from one side to the other.
    private func place(_ gone: Double, _ width: CGFloat, _ ground: CGFloat) -> CGPoint {
        let low = ground - 14
        let high = 36.0
        return CGPoint(x: 26 + gone * (width - 52), y: low - (low - high) * (1 - pow(2 * gone - 1, 2)))
    }
}

struct WidgetSun: View {
    let size: CGFloat
    var isMoon = false
    @Environment(\.widgetRenderingMode) private var mode

    private var isFull: Bool { mode == .fullColor }

    var body: some View {
        if isMoon {
            Image("crescent")
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.8, height: size * 0.8)
                .foregroundStyle(isFull ? Color(hex: "#f5f3ef") ?? .white : .white)
                .shadow(color: .white.opacity(isFull ? 0.15 : 0), radius: 11)
        } else if isFull {
            Circle()
                .fill(LinearGradient(colors: ["#fffaf0", "#ffc27a"].compactMap(Color.init(hex:)), startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
                .shadow(color: (Color(hex: "#ffc98a") ?? .clear).opacity(0.45), radius: 11)
        } else {
            Circle().fill(.white).frame(width: size, height: size).widgetAccentable()
        }
    }
}
