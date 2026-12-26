import AuthenticationServices
import SwiftUI

/// The settings are here: the accounts they added, each to sign in to with its own kind of
/// sign-in. The app can be opened at any time: an account left signed out keeps its Sign in
/// again in Settings.
struct ReconnectView: View {
    let accountIDs: [Account.ID]
    /// Later: back to where it was opened from.
    let close: () -> Void
    /// To the mail.
    let open: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The account whose provider's page is up.
    @State private var signingIn: Account.ID?
    /// The account whose password is asked for.
    @State private var asking: Account?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 8) {
                    title
                        .nimbraText(.subject)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    detail
                        .nimbraText(.subhead)
                        .foregroundStyle(Color.textSecondary)
                }
                .padding(.bottom, 16)
                ForEach(Array(accounts.enumerated()), id: \.element.id) { index, account in
                    ReconnectRow(
                        account: account, isSignedIn: !app.signedOut.contains(account.id), isWorking: signingIn == account.id
                    ) { signIn(account) }
                    .overlay(alignment: .top) {
                        if index > 0 { Divider().overlay(Color.borderSubtle) }
                    }
                }
                .disabled(app.isSigningIn)
            }
            .frame(maxWidth: Self.width, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 36)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Group {
                if waiting == 0 {
                    PrimaryButton("Open Nimbra", action: open)
                } else if waiting < accounts.count {
                    SecondaryButton("Open without waiting", action: open)
                } else {
                    SecondaryButton("Later", action: close)
                }
            }
            .disabled(app.isSigningIn)
            .frame(maxWidth: Self.width)
            .padding(.horizontal, 20)
            .padding(.top, 12)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background { Color.bgList.ignoresSafeArea() }
        }
        .animation(reduceMotion ? nil : .smooth, value: waiting)
        .sheet(item: $asking) { ReconnectSignInSheet(account: $0) }
    }

    private var accounts: [Account] {
        accountIDs.compactMap { id in app.accounts.first { $0.id == id } }
    }

    /// How many are still to sign in to.
    private var waiting: Int { accounts.count { app.signedOut.contains($0.id) } }

    private var title: Text {
        waiting == 0 ? Text("You’re all set") : Text("Reconnect your accounts")
    }

    private var detail: Text {
        if accounts.isEmpty { return Text("Your settings are here. Add an account to start.") }
        return waiting == 0
            ? Text("Your mail is on its way.")
            : Text("Your settings are here. Passwords stayed on your computer.")
    }

    private static let width: CGFloat = 440

    /// As Settings › an account signs it in again.
    private func signIn(_ account: Account) {
        guard let provider = account.provider else {
            asking = account
            return
        }
        signingIn = account.id
        Task {
            await app.signIn(with: provider, again: account.id, authenticate: webAuthenticationSession.authenticator)
            signingIn = nil
        }
    }
}

/// An account that came from the computer: greyed until it is signed in to, then checked.
private struct ReconnectRow: View {
    let account: Account
    let isSignedIn: Bool
    let isWorking: Bool
    let signIn: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // The largest sizes put Sign in under the address.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        Button(action: signIn) {
            layout {
                HStack(spacing: 14) {
                    AccountAvatar(account: account, size: 44)
                        .grayscale(isSignedIn ? 0 : 1)
                        .opacity(isSignedIn ? 1 : 0.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: account.name)
                            .nimbraText(.bodyMedium)
                            .foregroundStyle(Color.textPrimary)
                        Text(verbatim: account.email)
                            .nimbraText(.footnote)
                            .foregroundStyle(Color.textTertiary)
                    }
                    .lineLimit(1)
                    .opacity(isSignedIn ? 1 : 0.62)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if isSignedIn {
                    Icon(.check)
                        .foregroundStyle(Color.accentMint)
                        .transition(.opacity)
                } else if isWorking {
                    ProgressView().transition(.opacity)
                } else {
                    Text("Sign in")
                        .nimbraText(.subheadMedium)
                        .foregroundStyle(Color.accent)
                        .transition(.opacity)
                }
            }
            .padding(.vertical, 16)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!isSignedIn && !isWorking)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isSignedIn ? Text("Signed in") : Text(verbatim: ""))
        .accessibilityRemoveTraits(isSignedIn ? .isButton : [])
    }
}
