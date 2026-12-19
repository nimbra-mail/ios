import SwiftUI

/// What moves in Inbox zero's night (`Sky`): a falling star now and then, and the
/// artwork's stars glinting one at a time. Drawn over the aurora at `artwork`, its frame on
/// screen. Still with Reduce Motion, and started over each time Inbox zero is back on
/// screen, as the Mac rests its sky while the window is not in front.
struct NightSky: View {
    /// Where the aurora's artwork is drawn, in this view's points.
    let artwork: CGRect
    /// How much of the night shows (`Daylight.stars`): the stars glint less as the sun climbs.
    var night: Double = 1

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var born = Date.now
    private let sky = Sky()

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || scenePhase != .active)) { timeline in
            let time = timeline.date.timeIntervalSince(born)
            Canvas { context, size in
                guard !reduceMotion else { return }
                drawGlints(at: time, in: &context)
                drawFall(at: time, in: &context, size: size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { born = .now }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { born = .now }
        }
    }

    /// The night a star falls in: the band of stars above the glow, the width of the screen.
    private func night(width: CGFloat) -> CGRect {
        let top = artwork.minY - 140
        return CGRect(x: 0, y: top, width: width, height: artwork.minY + artwork.height * 0.34 - top)
    }

    private func drawFall(at time: Double, in context: inout GraphicsContext, size: CGSize) {
        guard let (fall, streak) = sky.streak(at: time) else { return }
        let night = night(width: size.width)
        let origin = CGPoint(x: night.minX + fall.x * night.width, y: night.minY + fall.y * night.height)
        let head = CGPoint(x: origin.x + streak.head.x, y: origin.y + streak.head.y)
        let tailEnd = CGPoint(x: origin.x + streak.tailEnd.x, y: origin.y + streak.tailEnd.y)
        var tail = Path()
        tail.move(to: tailEnd)
        tail.addLine(to: head)
        // Faint along the tail, bright at the head.
        context.stroke(
            tail,
            with: .linearGradient(
                Gradient(colors: [.white.opacity(0), .white.opacity(0.55 * streak.opacity)]),
                startPoint: tailEnd, endPoint: head
            ),
            style: StrokeStyle(lineWidth: 1.6, lineCap: .round)
        )
        let glow = CGRect(x: head.x - 2.5, y: head.y - 2.5, width: 5, height: 5)
        context.fill(Path(ellipseIn: glow), with: .color(.white.opacity(streak.opacity)))
    }

    private func drawGlints(at time: Double, in context: inout GraphicsContext) {
        guard night > 0 else { return }
        for glint in sky.glints(at: time) {
            let star = Sky.stars[glint.star]
            let center = CGPoint(
                x: artwork.minX + star.x * artwork.width,
                y: artwork.minY + star.y * artwork.height
            )
            let strength = glint.strength * night
            // A soft halo, and a four-pointed sparkle across it.
            let halo = 3.5 * strength
            context.fill(
                Path(ellipseIn: CGRect(x: center.x - halo, y: center.y - halo, width: halo * 2, height: halo * 2)),
                with: .radialGradient(
                    Gradient(colors: [.white.opacity(0.9 * strength), .white.opacity(0)]),
                    center: center, startRadius: 0, endRadius: halo
                )
            )
            let reach = 7 * strength
            var sparkle = Path()
            sparkle.move(to: CGPoint(x: center.x - reach, y: center.y))
            sparkle.addLine(to: CGPoint(x: center.x + reach, y: center.y))
            sparkle.move(to: CGPoint(x: center.x, y: center.y - reach))
            sparkle.addLine(to: CGPoint(x: center.x, y: center.y + reach))
            context.stroke(sparkle, with: .color(.white.opacity(0.7 * strength)), style: StrokeStyle(lineWidth: 0.8, lineCap: .round))
        }
    }
}
