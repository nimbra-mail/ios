import AuthenticationServices
import SwiftUI

/// 01 · Welcome: connect the first account.
struct WelcomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The window's size, safe areas included: an iPhone Duo's open screen lays the welcome
    /// out across its two halves.
    @State private var window: CGSize?

    var body: some View {
        Group {
            if isPadRegular {
                // The iPad's (01 · Welcome, both ways up): the words and the buttons together
                // in the middle, a little below it.
                VStack(spacing: 72) {
                    hero.frame(maxWidth: 440)
                    buttons.frame(width: Self.actionsWidth)
                }
                .offset(y: 18)
            } else {
                switch window.flatMap(DuoPosture.init(window:)) {
                // A Split View half in portrait keeps the crease clear as the open screen
                // does (01 · Welcome · Split left portrait).
                case nil where isSplitPortrait: portrait
                case nil where isSplitLandscape: splitLandscape
                // It scrolls when the text is too large for the screen.
                case nil: ViewThatFits(in: .vertical) { phone; ScrollView { phone } }
                case .landscape?: landscape
                case .portrait?: portrait
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            ZStack {
                Color.bgList
                // A soft sky behind the icon, like the desktop's first screen.
                RadialGradient(
                    colors: [Color.accent.opacity(0.34), Color.accentRose.opacity(0.08), .clear],
                    center: glowCenter, startRadius: 0,
                    endRadius: isPadRegular ? 420 : 260
                )
                .blur(radius: 40)
            }
            .ignoresSafeArea()
        }
        .onWindowSizeChange { window = $0 }
    }

    /// An iPad at full width or a wide split: its own layout. A compact iPad window takes
    /// the iPhone's (or the Duo's, by its size).
    private var isPadRegular: Bool {
        sizeClass == .regular && UIDevice.current.userInterfaceIdiom == .pad
    }

    /// 01 · Welcome: the icon and the words, then the sign-ins at the bottom (also the
    /// Duo's cover screen).
    private var phone: some View {
        VStack(spacing: 0) {
            Spacer()
            hero
            // The cover keeps the words just over the buttons (01 · Welcome · Cover).
            if isCover {
                Spacer().frame(height: Self.coverHeroGap)
            } else {
                Spacer()
            }
            actions
                .padding(.bottom, 16)
        }
    }

    /// A landscape Split View half (01 · Welcome · Split left landscape): the words near
    /// the top, the sign-ins at the bottom.
    private var splitLandscape: some View {
        VStack(spacing: 0) {
            hero
                .padding(.top, Self.splitLandscapeHeroTop)
            Spacer()
            actions
                .padding(.bottom, Self.splitLandscapeBottom)
        }
    }

    /// Half of an iPhone Duo's open portrait in Split View: narrower than any iPhone.
    private var isSplitPortrait: Bool {
        guard let window else { return false }
        return window.width < FloatingChrome.narrowWidth && window.height > window.width
    }

    /// Wider than any iPhone, narrower than the Duo's open screen: its cover, or half of it
    /// open in landscape in Split View (the shorter).
    private var isWiderThanPhone: Bool {
        guard let window, DuoPosture(window: window) == nil else { return false }
        return window.width > Self.widestPhone
    }

    private var isSplitLandscape: Bool {
        isWiderThanPhone && (window?.height ?? 0) < Self.coverHeight
    }

    /// An iPhone Duo's cover screen.
    private var isCover: Bool {
        isWiderThanPhone && !isSplitLandscape
    }

    /// 01 · Welcome · Open landscape: the icon and the words on the left half, the
    /// sign-ins on the right, each centred in its half, clear of the crease.
    private var landscape: some View {
        HStack(spacing: 0) {
            hero
                .frame(width: (window?.width ?? 0) / 2)
            actions
                .frame(maxWidth: .infinity)
        }
    }

    /// 01 · Welcome · Open portrait: the icon and the words above the crease, the
    /// sign-ins below it.
    private var portrait: some View {
        VStack(spacing: 0) {
            hero
                .padding(.bottom, Self.heroAboveCrease)
                .frame(maxWidth: .infinity, alignment: .bottom)
                .frame(height: (window?.height ?? 0) / 2, alignment: .bottom)
            actions
                .padding(.top, Self.actionsBelowCrease)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        // Halves of the whole screen: the crease is at its middle.
        .ignoresSafeArea(edges: .vertical)
    }

    private var hero: some View {
        VStack(spacing: 20) {
            Image(.appIconPreview)
                .resizable()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            Text("Connect your \(Text("inbox").font(NimbraTextStyle.largeTitleItalic.font))")
                .nimbraText(.largeTitle)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            if UIDevice.current.userInterfaceIdiom == .pad {
                // Wrapped where the line runs out, as in the frame.
                PlainWrapText(
                    text: String(localized: "Nimbra signs in with your provider. Your mail stays on this iPad, encrypted."),
                    style: .subhead, color: .textSecondary
                )
                .frame(width: 440)
            } else {
                Text("Nimbra signs in with your provider. Your mail stays on this iPhone, encrypted.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)
            }
        }
    }

    /// The sign-ins: the kit's 354 pt buttons, 24 pt in from an iPhone's sides and 20 pt
    /// from the cover screen's.
    private var actions: some View {
        buttons
            .frame(maxWidth: Self.actionsWidth)
            .padding(.horizontal, 20)
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            ProviderButton(title: "Continue with Google") {
                // While Google reviews Nimbra, a new Gmail account comes in with an app
                // password (`OAuthProvider.googleSignInForNew`).
                if OAuthProvider.googleSignInForNew { signIn(.google) } else { app.addingAccount = .gmail }
            } logo: {
                Image(.logoGoogle).resizable().frame(width: 20, height: 20)
            }
            ProviderButton(title: "Continue with Microsoft") { signIn(.microsoft) } logo: {
                MicrosoftLogo()
            }
            Button("Use another address") { app.addingAccount = .otherAddress }
                .nimbraText(.bodyMedium)
                .foregroundStyle(Color.accent)
                .padding(.top, 2)
            computerRow
            Text("Private by default. No ads, no tracking.")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textTertiary)
        }
        .disabled(app.isSigningIn)
    }

    /// For who already has Nimbra on a computer: quiet, under the sign-ins and a hairline.
    private var computerRow: some View {
        Button { app.setsUpFromComputer = true } label: {
            HStack(spacing: 12) {
                Icon(.smartphone).foregroundStyle(Color.accent)
                Text("Set up from my computer")
                    .nimbraText(.bodyMedium)
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Divider().overlay(Color.borderSubtle) }
    }

    /// Where the glow sits: over the icon (Figma: the Glow ellipse's centre).
    private var glowCenter: UnitPoint {
        if isPadRegular { return UnitPoint(x: 0.5, y: 0.48) }
        switch window.flatMap(DuoPosture.init(window:)) {
        case nil where isCover: return UnitPoint(x: 197 / 466, y: 230 / 678)
        case nil where isSplitLandscape: return UnitPoint(x: 0.5, y: 170 / 626)
        case nil where isSplitPortrait: return UnitPoint(x: 0.5, y: 270 / 890)
        case nil: return UnitPoint(x: 0.5, y: 0.32)
        case .landscape?: return UnitPoint(x: 0.25, y: 273 / 626)
        case .portrait?: return UnitPoint(x: 0.5, y: 270 / 890)
        }
    }

    private static let actionsWidth: CGFloat = 354
    private static let widestPhone: CGFloat = 440
    /// The cover screen's height: a Split View half in landscape is shorter.
    private static let coverHeight: CGFloat = 650
    private static let coverHeroGap: CGFloat = 34
    /// Split left landscape: the words 52 pt from the top, the buttons 12 pt over the home
    /// indicator.
    private static let splitLandscapeHeroTop: CGFloat = 52
    private static let splitLandscapeBottom: CGFloat = 12
    /// Open portrait: the words end 64 pt above the crease, the buttons start 96 pt below.
    private static let heroAboveCrease: CGFloat = 64
    private static let actionsBelowCrease: CGFloat = 96

    private func signIn(_ provider: OAuthProvider) {
        Task { await app.signIn(with: provider, authenticate: webAuthenticationSession.authenticator) }
    }
}

#Preview {
    WelcomeView().environment(AppModel.sample(signedIn: false))
}
