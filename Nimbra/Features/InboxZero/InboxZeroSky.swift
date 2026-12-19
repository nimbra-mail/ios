import SwiftUI

/// Inbox zero's sky, as the screen and its picture in Settings › Appearance draw it: the
/// aurora's glow (the Figma frame's own artwork) at `artwork`, its stars over it, as bright
/// as `night` lets them (`InboxZeroLook.starlight`), and the iPad's horizon, a hairline
/// across the glow, brightest in the middle.
struct InboxZeroSky: View {
    /// Where the aurora's artwork is drawn, in this view's points.
    let artwork: CGRect
    /// The horizon line; nil where the frame has none (the iPhone's).
    var horizon: CGRect?
    var night: Double = 1

    var body: some View {
        ZStack {
            Image(.aurora)
                .resizable()
                .frame(width: artwork.width, height: artwork.height)
                .position(x: artwork.midX, y: artwork.midY)
            // The artwork's stars, apart from its glow, so they can fade as the sun climbs.
            Image(.auroraStars)
                .resizable()
                .frame(width: artwork.width, height: artwork.height)
                .position(x: artwork.midX, y: artwork.midY)
                .opacity(night)
            if let horizon {
                LinearGradient(colors: [.clear, .horizon, .clear], startPoint: .leading, endPoint: .trailing)
                    .frame(width: horizon.width, height: horizon.height)
                    .position(x: horizon.midX, y: horizon.midY)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Classic's headline (`InboxZeroLook.classic`): "Inbox zero." in Instrument Serif, its
/// tail in the italic, on one line.
struct ClassicHeadline: View {
    var body: some View {
        Text("Inbox \(Text("zero.").font(NimbraTextStyle.displayItalic.font))")
            .nimbraText(.display)
            .foregroundStyle(Color.textPrimary)
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}
