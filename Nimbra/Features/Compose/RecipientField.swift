import SwiftUI

/// To, Cc or Bcc: the addresses as chips, then what is being typed. A comma or a
/// semicolon finishes an address, as do Return and leaving the field. What is left there and
/// is no address says so.
struct RecipientField: View {
    @Bindable var composer: Composer
    let field: Composer.Field
    var focus: FocusState<ComposeView.Focus?>.Binding
    /// Shows Cc and Bcc (To only, while they are hidden).
    var showCcBcc: (() -> Void)?
    let changed: () -> Void
    let submit: () -> Void

    var body: some View {
        ComposeField(label: label, spacing: 8, tap: { focus.wrappedValue = .recipients(field) }) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(composer.chips(field), id: \.self) { address in
                            RecipientChip(address: address) {
                                composer.setChips(composer.chips(field).filter { $0 != address }, field)
                                changed()
                            }
                        }
                        HStack(spacing: 6) {
                            if mistake != nil {
                                Icon(.alert, size: 16)
                                    .foregroundStyle(Color.accentRose)
                                    .accessibilityHidden(true)
                            }
                            TextField(
                                text: $composer[dynamicMember: Composer.typing(field)],
                                // Never the field's own name again: the row already says To, Cc or Bcc.
                                prompt: composer.chips(field).isEmpty && field == .to
                                    ? Text(verbatim: "name@example.com").foregroundStyle(Color.textFaint)
                                    : Text(verbatim: "")
                            ) {
                                Text(label)
                            }
                                .nimbraText(.subhead)
                                .foregroundStyle(mistake == nil ? Color.textPrimary : .accentRose)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.emailAddress)
                                .submitLabel(.next)
                                .focused(focus, equals: .recipients(field))
                                // Room to type beside the chips; less while another field is being typed in.
                                .frame(minWidth: focus.wrappedValue == .recipients(field) || composer.chips(field).isEmpty ? 24 : 8)
                                // As tall as a chip, so a field with chips is as tall as one without.
                                .frame(minHeight: ComposeField<EmptyView>.line)
                                .onSubmit(submit)
                                .accessibilityLabel(Text(label))
                        }
                    }
                    if let showCcBcc {
                        Button(action: showCcBcc) {
                            Text("Cc Bcc")
                                .nimbraText(.subhead)
                                .foregroundStyle(Color.textTertiary)
                                .frame(minHeight: 28)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Show Cc and Bcc"))
                    }
                }
                if let mistake {
                    Text("“\(mistake)” is not an email address.")
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.accentRose)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 4)
                        .transition(.opacity)
                }
            }
        }
        .onChange(of: composer[keyPath: Composer.typing(field)]) {
            composer.chipify(field, all: false)
            changed()
        }
        .onChange(of: focus.wrappedValue) { old, new in
            if old == .recipients(field), new != old {
                composer.chipify(field, all: true)
            }
        }
        .animation(.smooth(duration: 0.2), value: mistake)
        .onChange(of: mistake) { _, mistake in
            guard let mistake else { return }
            AccessibilityNotification.Announcement(String(localized: "“\(mistake)” is not an email address.")).post()
        }
    }

    /// What was left in the field that is not an address, once the cursor is elsewhere.
    private var mistake: String? {
        guard focus.wrappedValue != .recipients(field) else { return nil }
        return Recipients.mistake(in: composer[keyPath: Composer.typing(field)])
    }

    private var label: LocalizedStringKey {
        switch field {
        case .to: "To"
        case .cc: "Cc"
        case .bcc: "Bcc"
        }
    }
}
