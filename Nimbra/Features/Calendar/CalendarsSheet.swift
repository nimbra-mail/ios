import AuthenticationServices
import NimbraCore
import SwiftUI

/// The calendars shown, by account: a hidden one's events only say Busy. An account is
/// connected, signed in to again or taken out from here too.
struct CalendarsSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuthentication
    @State private var height: CGFloat = 420
    @State private var removing: CalendarAccount?
    @State private var connecting: CalDavStart?
    @State private var trouble: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                NavTitle(title: Text("Calendars shown"))
                    .frame(maxWidth: .infinity)
                ForEach(app.calendar.accounts, id: \.id) { account in group(account) }
                VStack(alignment: .leading, spacing: 8) {
                    connect
                    if let trouble {
                        Text(verbatim: trouble).nimbraText(.footnote).foregroundStyle(Color.accentAmber).padding(.horizontal, 4)
                    }
                    GroupFootnote("Hidden calendars show as Busy.")
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .sheetFits(height)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .sheet(item: $connecting) { CalDavSheet(start: $0) }
        .confirmationDialog(
            Text(verbatim: removing?.email ?? ""), isPresented: isRemoving, titleVisibility: .visible, presenting: removing
        ) { account in
            Button("Remove", role: .destructive) { Task { await app.disconnectCalendar(account.id) } }
            Button("Cancel", role: .cancel) {}
        } message: { account in
            Text("Nimbra forgets this account. Your events stay at \(account.service.name).")
        }
    }

    private var isRemoving: Binding<Bool> {
        Binding { removing != nil } set: { if !$0 { removing = nil } }
    }

    // MARK: An account

    private func group(_ account: CalendarAccount) -> some View {
        let calendars = app.calendar.agendas[account.id]?.calendars ?? []
        let isSignedOut = if case .SignedOut = app.calendar.troubles[account.id] { true } else { false }
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(verbatim: account.email)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Menu {
                    Button("Remove", role: .destructive) { removing = account }
                } label: {
                    Icon(.more, size: 18)
                        .foregroundStyle(Color.textTertiary)
                        .frame(width: 44, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: account.email))
            }
            .padding(.leading, 4)
            GroupCard {
                if isSignedOut {
                    GroupRow(icon: .alert, iconColor: .accentAmber, title: Text("Sign in again"), divider: false) {
                        EmptyView()
                    } action: { signIn(again: account) }
                } else if calendars.isEmpty {
                    GroupRow(icon: .loader, iconColor: .textTertiary, title: Text("Loading…"), divider: false) { EmptyView() }
                }
                ForEach(Array(calendars.enumerated()), id: \.element.id) { index, calendar in
                    row(calendar, divider: index > 0 || isSignedOut)
                }
            }
        }
    }

    private func row(_ calendar: CalendarInfo, divider: Bool) -> some View {
        Button {
            Task { await app.setCalendar(calendar, shown: !calendar.shown) }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    if calendar.shown {
                        Circle().fill(Color(calendar: calendar.color))
                        Icon(.check, size: 14).foregroundStyle(Color.white)
                    } else {
                        Circle().strokeBorder(Color(calendar: calendar.color), lineWidth: 1.5)
                    }
                }
                .frame(width: SelectionCheck.size, height: SelectionCheck.size)
                Text(verbatim: calendar.name)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 48)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { if divider { Divider().overlay(Color.borderSubtle) } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: calendar.name))
        .accessibilityAddTraits(calendar.shown ? [.isButton, .isSelected] : .isButton)
    }

    // MARK: Connecting

    private var connect: some View {
        CalendarServiceMenu(pick: { service in
            switch service {
            case .google: signIn(.google, email: nil)
            case .microsoft: signIn(.microsoft, email: nil)
            case .calDav, .zoho: connecting = CalDavStart()
            }
        }, label: {
            HStack(spacing: 10) {
                Icon(.plus, size: 18)
                Text("Connect another account…").nimbraText(.subheadMedium)
            }
            .foregroundStyle(Color.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
        })
        .disabled(app.calendar.isConnecting)
    }

    private func signIn(again account: CalendarAccount) {
        switch account.service {
        case .google: signIn(.google, email: account.email)
        case .microsoft: signIn(.microsoft, email: account.email)
        case .calDav: connecting = CalDavStart(user: account.email, server: account.server ?? "")
        case .zoho: trouble = CalendarError.NotSetUp.words
        }
    }

    private func signIn(_ provider: OAuthProvider, email: String?) {
        trouble = nil
        Task { trouble = await app.connectCalendar(provider, email: email, authenticate: webAuthentication.authenticator)?.words }
    }
}

extension CalendarService {
    /// A brand's name, the same in every language.
    var name: String {
        switch self {
        case .google: "Google"
        case .microsoft: "Microsoft"
        case .zoho: "Zoho"
        case .calDav: "CalDAV"
        }
    }
}
