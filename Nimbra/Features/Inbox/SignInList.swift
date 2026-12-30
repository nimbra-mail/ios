import AuthenticationServices
import SwiftUI

/// The accounts to sign in to, in the place of the mail they would bring: a mailbox whose
/// accounts are all signed out would otherwise look as if it loaded for ever.
struct SignInList: View {
    let accounts: [Account]
    /// A sign-in starts.
    var starts: () -> Void = {}
    /// To the mail, without the accounts left; nil while there is none.
    var open: (() -> Void)?
    @Environment(AppModel.self) private var app

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                accounts.count == 1 ? Text("Reconnect your account") : Text("Reconnect your accounts")
            }
            .nimbraText(.subject)
            .foregroundStyle(Color.textPrimary)
            .accessibilityAddTraits(.isHeader)
            Text("Sign in to get your mail.")
                .nimbraText(.subhead)
                .foregroundStyle(Color.textSecondary)
                .padding(.top, 8)
                .padding(.bottom, 16)
            SignInRows(accounts: accounts, starts: starts)
            if let open {
                SecondaryButton("Open without waiting", action: open)
                    .disabled(app.isSigningIn)
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: 440, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity)
    }
}

/// An account a row, signed in to with its own kind of sign-in: its provider's page, or its
/// password.
private struct SignInRows: View {
    let accounts: [Account]
    var starts: () -> Void = {}
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The account whose provider's page is up.
    @State private var signingIn: Account.ID?
    /// The account whose password is asked for.
    @State private var asking: Account?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(accounts) { account in
                SignInRow(
                    account: account, isSignedIn: !app.signedOut.contains(account.id), isWorking: signingIn == account.id
                ) { signIn(account) }
                .overlay(alignment: .top) {
                    if account.id != accounts.first?.id { Divider().overlay(Color.borderSubtle) }
                }
            }
        }
        .disabled(app.isSigningIn)
        .animation(reduceMotion ? nil : .smooth, value: app.signedOut)
        .sheet(item: $asking) { ReconnectSignInSheet(account: $0) }
    }

    /// As Settings › an account signs it in again.
    private func signIn(_ account: Account) {
        starts()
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

/// Greyed until it is signed in to, then checked.
private struct SignInRow: View {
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
                            .foregroundStyle(Color.textSecondary)
                    }
                    .lineLimit(1)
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

/// The line first in a mailbox that has mail to show while an account of it is signed out:
/// nothing else says that its new mail does not come.
struct SignedOutLine: View {
    let key: ListingKey?
    /// Over Inbox zero's sky: on a card, so it reads at any time of day.
    var overZero = false
    @Environment(AppModel.self) private var app
    /// The accounts the sheet lists, those signed in to since it opened too.
    @State private var listed: Listed?

    var body: some View {
        let accounts = app.signedOutAccounts(in: key)
        Group {
            if !accounts.isEmpty, !app.isSelecting(in: key) {
                Button { listed = Listed(accounts: accounts) } label: { line(accounts) }
                    .buttonStyle(.plain)
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.3), value: accounts.map(\.id))
        .sheet(item: $listed) { SignInSheet(accounts: $0.accounts) }
    }

    private func line(_ accounts: [Account]) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: -9) {
                ForEach(accounts.prefix(3)) { account in
                    AccountAvatar(account: account, size: 26)
                        .grayscale(1)
                        .padding(2)
                        .background(Color.bgList, in: .circle)
                }
            }
            // The first one's ring goes in the margin: its picture lines up with the mail's.
            .padding(.leading, -2)
            .accessibilityHidden(true)
            Text("\(accounts.count) accounts signed out")
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("Sign in")
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.accent)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .contentShape(.rect)
        .background {
            if overZero { RoundedRectangle(cornerRadius: 18).fill(Color.bgList).padding(.horizontal, 8) }
        }
        .accessibilityElement(children: .combine)
    }

    private struct Listed: Identifiable {
        let id = UUID()
        let accounts: [Account]
    }
}

/// The same list over a mailbox that has mail, as tall as its accounts. Closes once every
/// account is signed in to.
private struct SignInSheet: View {
    let accounts: [Account]
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var barHeight: CGFloat = 74
    @State private var rowsHeight: CGFloat = 240

    var body: some View {
        @Bindable var app = app
        VStack(spacing: 0) {
            SheetNavBar(accounts.count == 1 ? "Reconnect your account" : "Reconnect your accounts", leading: .close) { dismiss() }
                .padding(.top, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            ScrollView {
                SignInRows(accounts: accounts)
                    // The bar's margin: the avatars are as wide as Close, right under it.
                    .padding(.horizontal, 16)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { rowsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .presentationDetents([.height(barHeight + rowsHeight)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onChange(of: accounts.contains { app.signedOut.contains($0.id) }) { _, waiting in
            if !waiting { dismiss() }
        }
        // A sign-in that fails says so here: the window's own alert can't show over a sheet.
        .onAppear { app.showsSignInSheet = true }
        .onDisappear { app.showsSignInSheet = false }
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }
}
