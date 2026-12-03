import Accessibility
import SwiftUI

/// 08 · Settings · New address: an address the account sends from, typed in, with the name
/// it goes with. The engine checks it (an address, not the account's own, not there yet);
/// what it refuses shows under the fields (New address · Error).
struct NewAddressView: View {
    let accountID: Account.ID
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var refusal: String?
    @State private var isAdding = false
    @FocusState private var focus: Field?

    private enum Field: Hashable { case address, name }

    var body: some View {
        SettingsScreen(title: Text("New address")) {
            GroupCard {
                FieldRow("Address", divider: false) {
                    TextField("Address", text: $address, prompt: Text.fieldPrompt(verbatim: "name@example.com"))
                        .textContentType(.emailAddress)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focus, equals: .address)
                        .submitLabel(.next)
                        .onSubmit { focus = .name }
                }
                FieldRow("Name", divider: true) {
                    TextField("Name", text: $name, prompt: Text.fieldPrompt("Optional"))
                        .textContentType(.name)
                        .focused($focus, equals: .name)
                        .submitLabel(.done)
                        .onSubmit(add)
                }
            }
            .disabled(isAdding)
            if let refusal {
                Text(verbatim: refusal)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.accentRose)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)
                    .padding(.bottom, 6)
            } else {
                GroupFootnote("The name people see with this address. Mail you send from it goes out through this account’s server.")
            }
            Spacer().frame(height: 8)
            PrimaryButton("Add address", action: add)
                .disabled(isAdding || address.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .onChange(of: address) { refusal = nil }
        .onChange(of: refusal) { _, refusal in
            if let refusal { AccessibilityNotification.Announcement(refusal).post() }
        }
        .onAppear { focus = .address }
    }

    private func add() {
        guard !isAdding, !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        isAdding = true
        Task {
            let result = await app.addAlias(address, name: name, to: accountID)
            isAdding = false
            switch result {
            case .added: dismiss()
            case .refused(let message):
                refusal = message
                focus = .address
            case .failed: break
            }
        }
    }
}

#Preview {
    NavigationStack { NewAddressView(accountID: SampleData.personal.id) }
        .environment(AppModel.sample())
}
