import SwiftUI

/// The password (or API token) of an account that came from a computer, asked for as
/// Settings › an account does (`ImapSignInAgain`). Closes once its server took it.
struct ReconnectSignInSheet: View {
    let account: Account
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var barHeight: CGFloat = 74
    @State private var formHeight: CGFloat = 200

    var body: some View {
        VStack(spacing: 0) {
            NavTitle(title: Text(verbatim: account.email))
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 12)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { barHeight = $0 }
            ScrollView {
                VStack(spacing: 8) { ImapSignInAgain(account: account, isFirst: !app.firstSyncStore.hasLoaded(account.id)) }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 12)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { formHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.height(barHeight + formHeight)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onChange(of: app.signedOut.contains(account.id)) { _, isSignedOut in
            if !isSignedOut { dismiss() }
        }
    }
}
