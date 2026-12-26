import NimbraCore
import SwiftUI

/// A filter's page in Settings: one of the account's to change, or a new one (nil).
struct FilterPage: View {
    let accountID: Account.ID
    let filterID: MailFilter.ID?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var form: FilterForm?

    var body: some View {
        Group {
            if let form { FilterFormView(form: form) } else { Color.surfaceRaised }
        }
        .task {
            guard form == nil else { return }
            // Opened at launch, before the accounts are read.
            if app.accounts.isEmpty { await app.reloadAccounts() }
            if app.filters[accountID] == nil { await app.loadAllFilters() }
            form = app.filterForm(filterID, in: accountID)
            // Deleted elsewhere, or its account gone.
            if form == nil { dismiss() }
        }
    }
}

/// Filter messages like this: the page over the conversation, which it comes back to.
struct FilterSheet: View {
    let form: FilterForm
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var app = app
        NavigationStack {
            FilterFormView(form: form)
                .navigationDestination(for: SettingsRoute.self) { SettingsPage(route: $0) }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: {
                            Label { Text("Close") } icon: { Icon(.x).foregroundStyle(Color.textPrimary) }
                        }
                    }
                }
        }
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .task { if app.mailboxes[form.account] == nil { await app.loadMailboxes(form.account) } }
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }
}
