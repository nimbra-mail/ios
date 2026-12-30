import SwiftUI

/// Over the results when an account could not be asked: they are not all there is.
struct SearchMissed: View {
    @Environment(AppModel.self) private var app
    let retry: () -> Void

    var body: some View {
        WarningCard(spacing: 2) {
            text
                .nimbraText(.subhead)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            PillButton(title: Text("Try again"), action: retry)
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private var text: Text {
        if app.isOffline { return Text("You’re offline. Only mail already listed on this iPhone was searched.") }
        let names = app.spaceAccounts.filter { app.searchFailed.contains($0.id) }.map(\.email)
        return Text("\(names.formatted(.list(type: .and))) couldn’t be searched.")
    }
}
