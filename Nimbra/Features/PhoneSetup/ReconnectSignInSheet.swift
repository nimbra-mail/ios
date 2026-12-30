import SwiftUI

/// The password (or API token) of an account that came from a computer, asked for as
/// Settings › an account does (`ImapSignInAgain`). Closes once its server took it.
struct ReconnectSignInSheet: View {
    let account: Account
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SheetNavBar(verbatim: account.email, leading: .close) { dismiss() }
                .padding(.top, 10)
            ScrollView {
                VStack(spacing: 8) { ImapSignInAgain(account: account, isFirst: true) }
                    .padding(.horizontal, 20)
                    .padding(.top, 4)
                    .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
        .onChange(of: app.signedOut.contains(account.id)) { _, isSignedOut in
            if !isSignedOut { dismiss() }
        }
    }
}
