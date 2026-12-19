import SwiftUI

/// An Inbox zero look (`InboxZeroLook`) as a small picture of the screen, as the Mac's
/// tiles: its sky (`InboxZeroSky`), Classic's headline or the sun or the moon where the
/// clock puts it now, the horizon, and the day's line under it. Settings › Appearance ›
/// Inbox Zero lays the two of them out side by side.
struct InboxZeroTile: View {
    let look: InboxZeroLook
    let isSelected: Bool
    let action: () -> Void

    /// How large the headline and the disc are drawn in the picture, in points.
    private static let headline: CGFloat = 18
    private static let disc: CGFloat = 16

    var body: some View {
        PictureTile(name: Text(look.label), isSelected: isSelected, action: action) {
            // Once a minute, as the screen: the sun or the moon moves on.
            TimelineView(.everyMinute) { minute in
                GeometryReader { proxy in
                    picture(in: proxy.size, at: minute.date)
                }
            }
            .background(Color.bgList)
        }
    }

    private func picture(in size: CGSize, at date: Date) -> some View {
        let sky = Daylight.place(at: date)
        // The artwork wider than the picture: its stars across the top, its glow rising
        // from the bottom.
        let width = size.width * 1.3
        let height = width * InboxZeroView.aurora.height / InboxZeroView.aurora.width
        let artwork = CGRect(x: (size.width - width) / 2, y: -0.12 * height, width: width, height: height)
        let horizonY = size.height * 0.78
        let horizon = CGRect(x: 0, y: horizonY, width: size.width, height: 1)
        let highest = size.height * 0.36
        // The sun or the moon lower in the sky the lower it is, as on the screen, and
        // always over the horizon.
        let lowest = horizonY - Self.disc / 2 - 2
        return ZStack {
            InboxZeroSky(artwork: artwork, horizon: horizon, night: look.starlight(sky.body, height: sky.height))
            switch look {
            case .sunAndMoon:
                DaylightDisc(light: sky.body)
                    .frame(width: DaylightView.size, height: DaylightView.size)
                    .scaleEffect(Self.disc / DaylightView.size)
                    .position(x: size.width / 2, y: lowest + (highest - lowest) * sky.height)
            case .classic:
                ClassicHeadline()
                    .fixedSize()
                    .scaleEffect(Self.headline / NimbraTextStyle.display.size)
                    .position(x: size.width / 2, y: highest)
            }
            // The day's line, under the horizon.
            Capsule()
                .fill(look == .classic ? Color.textSecondary : Color.textTertiary)
                .frame(width: size.width * 0.4, height: 3)
                .position(x: size.width / 2, y: (horizonY + size.height) / 2)
        }
        // A picture: the same at every text size.
        .dynamicTypeSize(.large)
    }
}
