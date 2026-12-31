import AuthenticationServices
import NimbraCore
import SwiftUI

/// The calendar's page before any is connected: what it is for, and each mail account to
/// connect with one tap.
struct CalendarConnectView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthentication
    /// The address being signed in to; empty for another account.
    @State private var connecting: String?
    @State private var password: CalDavStart?
    @State private var trouble: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Icon(.calendar, size: 40)
                    .foregroundStyle(Color.accent)
                    .padding(.top, 40)
                Text("Your calendar, beside your mail")
                    .nimbraText(.title)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text("Nimbra talks to Google, Microsoft or iCloud directly. Your events stay on this iPhone and in your account.")
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textSecondary)
                GroupCard {
                    ForEach(Array(app.accountsWithoutCalendar.enumerated()), id: \.element.id) { index, account in
                        row(account, divider: index > 0)
                    }
                }
                .padding(.top, 14)
                if let trouble {
                    Text(verbatim: trouble)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.accentAmber)
                }
                CalendarServiceMenu(pick: { service in
                    switch service {
                    case .google: signIn(.google, email: nil)
                    case .microsoft: signIn(.microsoft, email: nil)
                    case .calDav, .zoho: password = CalDavStart()
                    }
                }, label: {
                    Text("Connect another account…")
                        .nimbraText(.subheadMedium)
                        .foregroundStyle(Color.accent)
                        .frame(minHeight: 44)
                        .contentShape(.rect)
                })
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .disabled(app.calendar.isConnecting)
        .sheet(item: $password) { CalDavSheet(start: $0) }
    }

    private func row(_ account: Account, divider: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: account.email)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: service(of: account))
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { connect(account) } label: {
                Text(connecting == account.email ? "Signing in…" : "Connect")
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.accent)
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 14)
                    .frame(minHeight: 36)
                    .background(Color.surfaceSelected, in: .capsule)
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Connect \(account.email)"))
        }
        .padding(.leading, 16)
        .padding(.trailing, 10)
        .padding(.vertical, 6)
        .overlay(alignment: .top) { if divider { Divider().overlay(Color.borderSubtle) } }
    }

    private func service(of account: Account) -> String {
        switch account.kind {
        case .gmail: "Google"
        case .microsoft: "Microsoft"
        default: "CalDAV"
        }
    }

    private func connect(_ account: Account) {
        switch account.kind {
        case .gmail: signIn(.google, email: account.email)
        case .microsoft: signIn(.microsoft, email: account.email)
        default: password = CalDavStart(user: account.email)
        }
    }

    private func signIn(_ provider: OAuthProvider, email: String?) {
        trouble = nil
        connecting = email ?? ""
        Task {
            trouble = await app.connectCalendar(provider, email: email, authenticate: webAuthentication.authenticator)?.words
            connecting = nil
        }
    }
}
