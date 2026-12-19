import SwiftUI

/// 07 · Inbox zero: the sun or the moon in the headline's place (`DaylightView`), as high
/// as the time of day puts it, the aurora (the Figma frame's own artwork: its glows, and its
/// stars, which fade as the sun climbs) rising from the bottom, a falling star now and then
/// and the stars glinting (`NightSky`), and the day's line over it. Laid out on the whole
/// screen as in the 402 × 874 frame, and arriving as on the Mac: the glow comes up, the sun
/// or the moon rises from the horizon, and the words settle into place (still with Reduce
/// Motion). The line is the day's, one of the Mac's 365, in the date's small capitals.
struct InboxZeroView: View {
    /// Where the aurora and the words sit: by the screen's size (iPhone, iPad), or an
    /// iPhone Duo's open screen.
    var layout = Layout.bySize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrived = false
    /// What covers the screen's leading side (the iPad's sidebar): the words center on the
    /// rest.
    var leadingInset: CGFloat = 0
    /// How far the list over it is pulled down (pull to refresh): the sun or the moon comes
    /// down with it, so the chips never reach it; the sky and the day's line stay.
    var pull: CGFloat = 0

    var body: some View {
        // Once a minute: the sun or the moon moves on, and the day's line changes at midnight.
        TimelineView(.everyMinute) { minute in
            GeometryReader { proxy in
                // The day's line (`DailyLine`), a new one each day as on the Mac.
                let day = DailyLine.line(for: minute.date)
                let place = Placement(size: proxy.size, leadingInset: leadingInset, layout: layout)
                let sky = Daylight.place(at: minute.date)
                let night = Daylight.stars(sky.body, height: sky.height)
                ZStack {
                    Color.bgList
                    Image(.aurora)
                        .resizable()
                        .frame(width: place.aurora.width, height: place.aurora.height)
                        .position(x: place.aurora.midX, y: place.aurora.midY)
                        .opacity(arrived ? 1 : 0)
                        .accessibilityHidden(true)
                    // The artwork's stars, apart from its glow, so they can fade as the sun climbs.
                    Image(.auroraStars)
                        .resizable()
                        .frame(width: place.aurora.width, height: place.aurora.height)
                        .position(x: place.aurora.midX, y: place.aurora.midY)
                        .opacity(arrived ? night : 0)
                        .accessibilityHidden(true)
                    // The iPad's horizon: a hairline across the glow, brightest in the middle.
                    if let horizon = place.horizon {
                        LinearGradient(colors: [.clear, .horizon, .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: horizon.width, height: horizon.height)
                            .position(x: horizon.midX, y: horizon.midY)
                            .opacity(arrived ? 1 : 0)
                            .accessibilityHidden(true)
                    }
                    // Now and then a star falls, and the stars glint (`NightSky`), as on the Mac.
                    NightSky(artwork: place.aurora, night: night)
                    .opacity(arrived ? 1 : 0)
                    // The sun or the moon, where the headline was, rising from the horizon.
                    DaylightView(
                        sky.body, height: sky.height,
                        centerX: place.centerX, highest: place.heroY, horizon: place.horizonY
                    )
                    .offset(y: pull)
                    VStack(spacing: 12) {
                        // In the date's small capitals, as on the Mac.
                        Text(verbatim: day.line.uppercased())
                            .nimbraText(.overline)
                            .foregroundStyle(Color.textTertiary)
                            .accessibilityLabel(Text(verbatim: day.line))
                        if let author = day.author {
                            // A quote's author, set apart below it, fainter.
                            Text(verbatim: author.uppercased())
                                .nimbraText(.overline)
                                .foregroundStyle(Color.textFaint)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 20)
                    .accessibilityElement(children: .combine)
                    .frame(maxWidth: place.textWidth)
                    .position(x: place.centerX, y: place.lineY)
                    .offset(y: arrived || reduceMotion ? 0 : 8)
                    .opacity(arrived ? 1 : 0)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .onAppear {
            withAnimation(.easeOut(duration: reduceMotion ? 0.3 : 1.2)) { arrived = true }
        }
    }

    /// The aurora's size in points (the frame's, with its glow's reach).
    private static let aurora = CGSize(width: 1066.4, height: 644.8)

    /// Where the artwork and the words go: as in the iPhone's 402 × 874 frame, or the
    /// iPad's 1376 × 1032 and 1032 × 1376 (the aurora larger and higher, the words over the
    /// space beside the sidebar).
    private struct Placement {
        var aurora: CGRect
        /// The iPad's horizon line; the iPhone's frame has none.
        var horizon: CGRect?
        var centerX: CGFloat
        /// Where the sun or the moon sits at its highest (the headline's place).
        var heroY: CGFloat
        var lineY: CGFloat
        /// Where it rises from and sets: the iPad's horizon, or a little above the day's
        /// line (the iPhone's frame has no line for it).
        var horizonY: CGFloat
        /// How wide the words may be (the Duo's list half); nil: the screen's.
        var textWidth: CGFloat?

        init(size: CGSize, leadingInset: CGFloat, layout: Layout) {
            let width = size.width, height = size.height
            centerX = leadingInset + (width - leadingInset) / 2
            switch layout {
            case .duoLandscape(let listWidth):
                // The artwork's left edge 100 pt off the screen, its top 436 pt above the
                // bottom; the headline and the line 70 pt apart, over the list's half.
                aurora = CGRect(
                    x: -100 - (InboxZeroView.aurora.width - Self.duoArtworkWidth) / 2, y: height - 436,
                    width: InboxZeroView.aurora.width, height: InboxZeroView.aurora.height
                )
                centerX = listWidth / 2
                heroY = height / 2 - 80
                lineY = height / 2 - 10
                horizonY = lineY - 32
                textWidth = listWidth
                return
            case .duoPortrait:
                // The headline 113 pt above the crease, the line 133 pt below it.
                aurora = CGRect(
                    x: width / 2 - 10 - InboxZeroView.aurora.width / 2, y: height - 476,
                    width: InboxZeroView.aurora.width, height: InboxZeroView.aurora.height
                )
                heroY = height / 2 - 113
                lineY = height / 2 + 133
                // Above the crease, not across it.
                horizonY = height / 2 - 20
                return
            case .bySize:
                break
            }
            if width < 700 {
                // Its top 475.6 pt above the bottom, 10 pt left of center, as in the frame.
                aurora = CGRect(
                    x: width / 2 - 10 - InboxZeroView.aurora.width / 2, y: height - 475.6,
                    width: InboxZeroView.aurora.width, height: InboxZeroView.aurora.height
                )
                heroY = height * 295 / 874
                lineY = height - 201
                horizonY = lineY - 48
            } else if width > height {
                // 1636.8 wide from 130 pt left of the screen, its glow's top 854 pt above the bottom.
                aurora = Self.aurora(width: 1636.8 * width / 1376, centerX: width / 2, top: height - 854 * height / 1032)
                heroY = height * 356 / 1032
                horizon = CGRect(x: 0, y: height - 151 * height / 1032, width: width, height: 1.364)
                lineY = Self.belowHorizon(horizon, height: height)
                horizonY = horizon?.midY ?? lineY - 48
            } else {
                // 2046 wide, centered, its glow's top 1108 pt above the bottom.
                aurora = Self.aurora(width: 2046 * width / 1032, centerX: width / 2, top: height - 1108 * height / 1376)
                heroY = height * 456 / 1376
                horizon = CGRect(x: 0, y: height - 229.2 * height / 1376, width: width, height: 1.705)
                lineY = Self.belowHorizon(horizon, height: height)
                horizonY = horizon?.midY ?? lineY - 48
            }
        }

        /// The iPad's day's line: under the horizon, in the middle of the ground below it (a
        /// little higher, clear of the home indicator).
        private static func belowHorizon(_ horizon: CGRect?, height: CGFloat) -> CGFloat {
            guard let horizon else { return height - 120 }
            return horizon.midY + (height - horizon.midY) / 2 - 8
        }

        /// The aurora's dots and horizon, without the glow's reach (Figma: 744 pt).
        private static let duoArtworkWidth: CGFloat = 744

        private static func aurora(width: CGFloat, centerX: CGFloat, top: CGFloat) -> CGRect {
            let height = width * InboxZeroView.aurora.height / InboxZeroView.aurora.width
            return CGRect(x: centerX - width / 2, y: top, width: width, height: height)
        }
    }
}

extension InboxZeroView {
    /// Where things go on the screen (Figma: 07 · Inbox zero; its iPad twins; and its Open
    /// landscape and Open portrait twins on the iPhone Duo page).
    enum Layout: Equatable {
        /// The iPhone's 402 × 874 frame, or the iPad's, by the screen's size.
        case bySize
        /// Open landscape: the words centred over the list's half (`listWidth`), the
        /// aurora rising across both halves.
        case duoLandscape(listWidth: CGFloat)
        /// Open portrait: the headline above the crease, the line below it.
        case duoPortrait
    }
}

#Preview {
    InboxZeroView()
}
