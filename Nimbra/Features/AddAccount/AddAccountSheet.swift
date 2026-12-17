import SwiftUI

/// The add-account sheet: the providers (09), and another address's setup (10) or the Gmail
/// form on top of them, or either on its own from Welcome.
struct AddAccountSheet: View {
    let start: AddAccountStart
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    /// The setup shown over the providers: another address, or Gmail.
    @State private var setup: AddAccountStart?

    var body: some View {
        @Bindable var app = app
        Group {
            if start != .providers {
                ImapSetupView(gmail: start == .gmail, leading: .close, leave: { dismiss() }, done: { dismiss() })
            } else if let setup {
                ImapSetupView(gmail: setup == .gmail, leading: .back, leave: { withAnimation(.smooth) { self.setup = nil } }, done: { dismiss() })
                    .transition(.move(edge: .trailing))
            } else {
                AddAccountView(
                    close: { dismiss() },
                    otherAddress: { withAnimation(.smooth) { setup = .otherAddress } },
                    gmail: { withAnimation(.smooth) { setup = .gmail } }
                )
                .transition(.move(edge: .leading))
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.surfaceRaised)
        .presentationBackground(Color.surfaceRaised)
        .presentationDragIndicator(.visible)
        .alert(app.alert?.title ?? "", isPresented: $app.showsAlert, presenting: app.alert) { _ in
            Button("OK", role: .cancel) {}
        } message: { error in
            Text(verbatim: error.message)
        }
    }
}
