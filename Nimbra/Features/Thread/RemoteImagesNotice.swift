import SwiftUI

/// Above a message whose remote images are hidden: why, and Load images, as on the Mac.
/// When the message passed DMARC, Load images is a menu that also offers to always load
/// images from the sender or their domain (`choices`).
struct RemoteImagesNotice: View {
    /// What "Always from" can add for this message; empty: Load images is a plain button.
    var choices: [ImagesSource] = []
    let load: () -> Void
    var always: (ImagesSource) -> Void = { _ in }

    var body: some View {
        HStack(spacing: 12) {
            Icon(.eye, size: 18)
                .foregroundStyle(Color.textTertiary)
            Text("Remote images are hidden to protect your privacy.")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            if choices.isEmpty {
                Button(action: load) { label }
                    .buttonStyle(.plain)
            } else {
                Menu {
                    Button("This message only", action: load)
                    Section {
                        ForEach(choices, id: \.self) { choice in
                            Button {
                                always(choice)
                            } label: {
                                Text("Always from \(Text(verbatim: choice.entry))")
                            }
                        }
                    }
                } label: {
                    label
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 4)
        .background(Color.surfaceHover, in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.borderSubtle))
    }

    private var label: some View {
        Text("Load images")
            .nimbraText(.subheadMedium)
            .foregroundStyle(Color.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}
