import NimbraCore
import SwiftUI

/// The account's signatures to sign this message with, No signature, and New signature,
/// in a popover under the signature that was tapped. The one in use has a check.
struct SignatureMenu: View {
    let signatures: [SignatureInfo]
    /// The signature in use: nil for none.
    let selected: String?
    /// A signature was picked (nil: none).
    let pick: (SignatureInfo?) -> Void
    /// New signature was chosen.
    let create: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(signatures, id: \.id) { signature in
                row(
                    signature.name.isEmpty ? Text("Signature") : Text(verbatim: signature.name),
                    checked: signature.id == selected
                ) { pick(signature) }
            }
            row(Text("No signature"), checked: selected == nil) { pick(nil) }
            Rectangle().fill(Color.borderSubtle).frame(height: 1)
            Button(action: create) {
                HStack(spacing: 10) {
                    Icon(.plus, size: 18)
                    Text("New signature")
                        .nimbraText(.body)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 6)
        .frame(minWidth: 240)
    }

    private func row(_ title: Text, checked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                title
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 12)
                if checked {
                    Icon(.check, size: 18)
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}
