import Accessibility
import SwiftUI

/// A list of addresses kept with an account (Always Bcc, shared mailboxes): a row for each,
/// removed with a swipe, a field to add one, what was refused or what the list does under
/// them, and the button that adds it.
struct AddressListEditor: View {
    let addresses: [String]
    let placeholder: String
    let footnote: Text
    /// The button while it adds (asking a server first); nil keeps its title.
    var addingTitle: LocalizedStringKey?
    /// VoiceOver's name for removing a row.
    let removeName: LocalizedStringKey
    let add: (String) async -> AppModel.AliasAdding
    let remove: (String) async -> Void

    @State private var typed = ""
    @State private var refusal: String?
    @State private var isAdding = false
    /// The row swiped open, by address.
    @State private var openRow: String?
    @FocusState private var isTyping: Bool

    private var isBlank: Bool { typed.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        if !addresses.isEmpty {
            GroupCard {
                ForEach(Array(addresses.enumerated()), id: \.element) { index, address in
                    ListRow(Text(verbatim: address), icon: .mail, divider: index > 0)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        // Opaque over the button as it slides: the card's own fill on the sheet's.
                        .background(Color.surfaceHover)
                        .background(Color.surfaceRaised)
                        .swipeRow(
                            id: address,
                            openRow: $openRow,
                            trailing: [
                                SwipeAction(id: "remove", icon: .trash, title: "Remove", accessibilityName: removeName, role: .destructive) {
                                    Task { await remove(address) }
                                },
                            ],
                            fullSwipeTrailing: true
                        )
                }
            }
        }
        GroupCard {
            FieldRow("Address", divider: false) {
                TextField("Address", text: $typed, prompt: Text.fieldPrompt(verbatim: placeholder))
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($isTyping)
                    .submitLabel(.done)
                    .onSubmit(submit)
            }
        }
        .disabled(isAdding)
        .onChange(of: typed) { refusal = nil }
        .onChange(of: refusal) { _, refusal in
            if let refusal { AccessibilityNotification.Announcement(refusal).post() }
        }
        if let refusal {
            Text(verbatim: refusal)
                .nimbraText(.footnote)
                .foregroundStyle(Color.accentRose)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
                .padding(.top, 2)
                .padding(.bottom, 6)
        } else {
            GroupFootnote(footnote)
        }
        Spacer().frame(height: 8)
        PrimaryButton(isAdding ? addingTitle ?? "Add" : "Add", action: submit)
            .disabled(isAdding || isBlank)
    }

    private func submit() {
        guard !isAdding, !isBlank else { return }
        isAdding = true
        Task {
            let result = await add(typed)
            isAdding = false
            switch result {
            case .added: typed = ""
            case .refused(let message):
                refusal = message
                isTyping = true
            case .failed: break
            }
        }
    }
}
