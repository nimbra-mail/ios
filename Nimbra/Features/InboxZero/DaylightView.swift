import SwiftUI

/// The sun or the moon over Inbox zero (`Daylight`), in the headline's place as on the Mac:
/// centred on `centerX`, at `highest` when it is at its highest and on `horizon` when it is
/// on it, clipped at the horizon. Each time it comes up it rises from under the horizon into
/// its place, its glow swelling as it arrives (already there with Reduce Motion).
struct DaylightView: View {
    let light: Daylight.Body
    /// How high it is: 0 on the horizon, 1 at its highest.
    let height: Double
    let centerX: CGFloat
    let highest: CGFloat
    let horizon: CGFloat

    /// Its size, in points: as the Mac's beside its headline (104 by 72), by iOS's display
    /// type (64).
    static let size: CGFloat = 92

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.distantFuture
    @State private var risen = false

    init(_ body: Daylight.Body, height: Double, centerX: CGFloat, highest: CGFloat, horizon: CGFloat) {
        light = body
        self.height = height
        self.centerX = centerX
        self.highest = highest
        self.horizon = horizon
    }

    var body: some View {
        TimelineView(.animation(paused: risen || reduceMotion)) { frame in
            let progress = reduceMotion || risen ? 1 : frame.date.timeIntervalSince(start) / Daylight.rise
            let size = Self.size
            // Its place by how high it is, and below the horizon (out of sight) before it rises.
            let place = horizon + (highest - horizon) * height
            let under = horizon + size / 2 + 48
            let y = under + (place - under) * Daylight.up(progress)
            DaylightDisc(light: light, glow: Daylight.glow(progress))
                .frame(width: size, height: size)
                .position(x: centerX, y: y)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .mask(alignment: .top) {
            Rectangle().frame(height: max(horizon, 0))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear {
            risen = false
            // After the sky comes up, as on the Mac.
            start = .now + 0.5
        }
        .task {
            try? await Task.sleep(for: .seconds(0.5 + Daylight.rise))
            risen = true
        }
    }
}

/// The sun's or the moon's disc and the light around it, at `DaylightView.size`: on Inbox
/// zero and in its picture in Settings › Appearance. `glow` is how bright its light is (1:
/// as it settles).
struct DaylightDisc: View {
    let light: Daylight.Body
    var glow: Double = 1

    var body: some View {
        switch light {
        case .sun:
            ZStack {
                // Soft layers, each twice as wide and fainter, as the Mac's.
                halo(.sunGlow, layers: [(12, 0.30), (24, 0.22), (48, 0.15), (96, 0.10), (192, 0.06)], glow: glow)
                Circle()
                    .fill(LinearGradient(
                        colors: [.sunTop, .sunBottom],
                        startPoint: UnitPoint(x: 0.67, y: 0),
                        endPoint: UnitPoint(x: 0.33, y: 1)
                    ))
            }
        case .moon:
            ZStack {
                halo(.moonGlow, layers: [(12, 0.14), (24, 0.11), (48, 0.085), (96, 0.06), (192, 0.04)], glow: glow)
                Circle().fill(Color.textPrimary.opacity(0.035))
                // The kit's crescent at the disc's size (not `Icon`'s, which follows the
                // text size).
                Image(NimbraIcon.crescent.rawValue)
                    .resizable()
                    .renderingMode(.template)
                    .foregroundStyle(Color.textPrimary)
            }
        }
    }

    /// Light around the disc, as the Mac's shadows: for each layer, the disc blurred by
    /// `blur` (a shadow's blur, twice its spread) at `alpha`, drawn as its falloff.
    private func halo(_ color: Color, layers: [(blur: CGFloat, alpha: Double)], glow: Double) -> some View {
        let radius = DaylightView.size / 2
        return ZStack {
            ForEach(layers.indices, id: \.self) { index in
                let layer = layers[index]
                let reach = radius + 1.5 * layer.blur
                RadialGradient(
                    stops: Self.falloff(radius: radius, blur: layer.blur).map {
                        .init(color: color.opacity(layer.alpha * glow * $0.strength), location: $0.distance / reach)
                    },
                    center: .center,
                    startRadius: 0,
                    endRadius: reach
                )
                .frame(width: reach * 2, height: reach * 2)
            }
        }
        .frame(width: DaylightView.size, height: DaylightView.size)
    }

    /// How a disc of `radius` blurred by `blur` fades from its middle: its strength at
    /// each distance, half at the rim, out to nothing three spreads past it (the normal
    /// curve, by its logistic likeness).
    static func falloff(radius: CGFloat, blur: CGFloat) -> [(distance: CGFloat, strength: Double)] {
        let sigma = max(blur / 2, 0.5)
        let distances = [0] + (-2...3).map { radius + CGFloat($0) * sigma }.filter { $0 > 0 }
        return distances.enumerated().map { index, distance in
            let strength = index == distances.count - 1 ? 0 : 1 / (1 + exp(-1.702 * Double((radius - distance) / sigma)))
            return (distance, strength)
        }
    }
}
