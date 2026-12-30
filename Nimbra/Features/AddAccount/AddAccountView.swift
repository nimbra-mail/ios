import AuthenticationServices
import SwiftUI

/// 09 · Add account: a welcome in Welcome's voice (its glow, the serif title), then
/// Google, Microsoft and another address as cards, each saying what it covers.
struct AddAccountView: View {
    let close: () -> Void
    let otherAddress: () -> Void
    /// The Gmail form, with an app password: the Google card's, while Google's sign-in is
    /// closed to new accounts (`OAuthProvider.googleSignInForNew`).
    let gmail: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Off until the sheet is up, then each part comes in after the one above it.
    @State private var arrived = false
    /// The provider being signed in with: its card shows it is working.
    @State private var signingIn: OAuthProvider?
    /// The visible height, so a short page sits in the middle (the iPad's sheet).
    @State private var visible: CGFloat = 0

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                    .padding(.bottom, 32)
                VStack(spacing: 12) {
                    ProviderCard(
                        title: "Google",
                        detail: OAuthProvider.googleSignInForNew
                            ? "Gmail and Google Workspace. You sign in on Google’s page."
                            : "Gmail, with an app password from your Google Account.",
                        isWorking: signingIn == .google
                    ) {
                        if OAuthProvider.googleSignInForNew { signIn(.google) } else { gmail() }
                    } logo: {
                        Image(.logoGoogle).resizable().frame(width: 22, height: 22)
                    }
                    .arrival(arrived, order: 2, reduceMotion: reduceMotion)
                    ProviderCard(
                        title: "Microsoft",
                        detail: "Outlook.com, Hotmail and Microsoft 365. You sign in on Microsoft’s page.",
                        isWorking: signingIn == .microsoft
                    ) { signIn(.microsoft) } logo: {
                        MicrosoftLogo()
                    }
                    .arrival(arrived, order: 3, reduceMotion: reduceMotion)
                    ProviderCard(
                        title: "Another address",
                        detail: "Zoho, iCloud, Fastmail, Yahoo or your own domain. Nimbra finds the servers.",
                        isWorking: false,
                        action: otherAddress
                    ) {
                        Icon(.mail, size: 20)
                            .foregroundStyle(Color.accent)
                    }
                    .arrival(arrived, order: 4, reduceMotion: reduceMotion)
                }
                .disabled(app.isSigningIn)
                HStack(spacing: 6) {
                    Icon(.lock, size: 13)
                    Text("Private by default. No ads, no tracking.")
                        .nimbraText(.footnote)
                }
                .foregroundStyle(Color.textTertiary)
                .accessibilityElement(children: .combine)
                .padding(.top, 24)
                .arrival(arrived, order: 5, reduceMotion: reduceMotion)
            }
            .frame(maxWidth: Self.width)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity, minHeight: visible)
        }
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height } action: { _, height in
            visible = height
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                GlassIconButton(icon: .x, label: "Close", action: close)
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 18)
        }
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.6)) { arrived = true }
        }
        .onChange(of: app.isSigningIn) { _, isSigningIn in
            if !isSigningIn { signingIn = nil }
        }
    }

    /// The providers fanned out over the glow, the title and the line on privacy.
    private var hero: some View {
        VStack(spacing: 14) {
            ProviderFan(arrived: arrived, reduceMotion: reduceMotion)
                .background { glow }
                .padding(.bottom, 10)
            Text("Add another \(Text("inbox").font(NimbraTextStyle.largeTitleItalic.font))")
                .nimbraText(.largeTitle)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .arrival(arrived, order: 1, reduceMotion: reduceMotion)
            Group {
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Text("Nimbra signs in with your provider. Your mail stays on this iPad, encrypted.")
                } else {
                    Text("Nimbra signs in with your provider. Your mail stays on this iPhone, encrypted.")
                }
            }
            .nimbraText(.subhead)
            .foregroundStyle(Color.textSecondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: 320)
            .arrival(arrived, order: 1, reduceMotion: reduceMotion)
        }
    }

    /// Welcome's sky: violet into rose behind the fan, fading before the cards.
    private var glow: some View {
        RadialGradient(
            colors: [Color.accent.opacity(0.32), Color.accentRose.opacity(0.10), .clear],
            center: .center, startRadius: 0, endRadius: 220
        )
        .frame(width: 520, height: 420)
        .blur(radius: 36)
        .opacity(arrived ? 1 : 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private static let width: CGFloat = 440

    private func signIn(_ provider: OAuthProvider) {
        signingIn = provider
        Task {
            if await app.signIn(with: provider, authenticate: webAuthenticationSession.authenticator) {
                close()
            }
            signingIn = nil
        }
    }
}

/// Google, Microsoft and a mail glyph on raised tiles, fanned out and overlapping: what
/// can be added, at a glance. They rise into place as the sheet comes up.
private struct ProviderFan: View {
    let arrived: Bool
    let reduceMotion: Bool

    var body: some View {
        HStack(spacing: -14) {
            tile(angle: -10, lift: 6, order: 0) {
                Image(.logoGoogle).resizable().frame(width: 28, height: 28)
            }
            tile(angle: 0, lift: -4, order: 1, fill: AnyShapeStyle(.brandButton)) {
                Icon(.mail, size: 28)
                    .foregroundStyle(.white)
            }
            .zIndex(1)
            tile(angle: 10, lift: 6, order: 2) {
                MicrosoftLogo()
                    .scaleEffect(1.35)
            }
        }
        .accessibilityHidden(true)
    }

    private func tile<Logo: View>(
        angle: Double, lift: CGFloat, order: Int,
        fill: AnyShapeStyle = AnyShapeStyle(Color.surfaceHover),
        @ViewBuilder logo: () -> Logo
    ) -> some View {
        logo()
            .frame(width: Self.size, height: Self.size)
            // Solid, so the tiles overlap rather than show through each other.
            .background(fill, in: .rect(cornerRadius: Self.radius))
            .background(Color.surfaceRaised, in: .rect(cornerRadius: Self.radius))
            .overlay(RoundedRectangle(cornerRadius: Self.radius).strokeBorder(Color.borderSubtle))
            .shadow(color: .black.opacity(0.22), radius: 14, y: 8)
            .rotationEffect(.degrees(arrived || reduceMotion ? angle : 0))
            .offset(y: arrived || reduceMotion ? lift : 18)
            .opacity(arrived ? 1 : 0)
            .animation(
                reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.7, bounce: 0.35).delay(0.05 * Double(order)),
                value: arrived
            )
    }

    private static let size: CGFloat = 68
    private static let radius: CGFloat = 20
}

/// A way to add an account: its logo on a tile, its name and what it covers, and a
/// chevron (a spinner while it signs in).
private struct ProviderCard<Logo: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let isWorking: Bool
    let action: () -> Void
    @ViewBuilder let logo: Logo

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                logo
                    .frame(width: 44, height: 44)
                    .background(Color.surfaceRaised, in: .rect(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.borderSubtle))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .nimbraText(.headline)
                        .foregroundStyle(Color.textPrimary)
                    Text(detail)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                ZStack {
                    if isWorking {
                        ProgressView()
                            .controlSize(.small)
                            .transition(.opacity)
                    } else {
                        Icon(.next, size: 16)
                            .foregroundStyle(Color.textTertiary)
                            .transition(.opacity)
                    }
                }
                .frame(width: 20)
                .animation(.smooth(duration: 0.2), value: isWorking)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .background(Color.surfaceHover, in: .rect(cornerRadius: 20))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Color.borderSubtle))
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(PressableCardStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// Gives under the finger: a touch smaller and dimmer while pressed.
private struct PressableCardStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.smooth(duration: 0.18), value: configuration.isPressed)
    }
}

private extension View {
    /// Fades and rises into place, after the parts before it.
    func arrival(_ arrived: Bool, order: Int, reduceMotion: Bool) -> some View {
        self
            .opacity(arrived ? 1 : 0)
            .offset(y: arrived || reduceMotion ? 0 : 14)
            .animation(
                reduceMotion ? .easeOut(duration: 0.2) : .smooth(duration: 0.55).delay(0.12 + 0.06 * Double(order)),
                value: arrived
            )
    }
}

#Preview {
    Color.clear.sheet(isPresented: .constant(true)) {
        AddAccountView(close: {}, otherAddress: {}, gmail: {})
            .presentationBackground(Color.surfaceRaised)
            .presentationDragIndicator(.visible)
    }
    .environment(AppModel.sample())
}
