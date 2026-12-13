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
        .imagesStrip()
    }

    private var label: some View {
        Text("Load images").imagesStripButton()
    }
}

/// Above a message in the reader whose images are not as Settings has them (Show images in
/// reader mode), as on the Mac: left out, with Show images for its conversation, or shown
/// against Settings, with Hide images, the way back.
struct ReaderImagesStrip: View {
    /// The images are shown (against Settings, which leaves them out).
    let shown: Bool
    let flip: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Icon(.image, size: 18)
                .foregroundStyle(Color.textTertiary)
            Group {
                if shown { Text("Images are shown in reader mode.") } else { Text("Images are hidden in reader mode.") }
            }
            .nimbraText(.footnote)
            .foregroundStyle(Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            Button(action: flip) {
                Group {
                    if shown { Text("Hide images") } else { Text("Show images") }
                }
                .imagesStripButton()
            }
            .buttonStyle(.plain)
        }
        .imagesStrip()
    }
}

private extension View {
    /// The strip's card, as the kit's notice over a message.
    func imagesStrip() -> some View {
        padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, 4)
            .background(Color.surfaceHover, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.borderSubtle))
    }

    /// The strip's button: accent words, a 44pt target.
    func imagesStripButton() -> some View {
        nimbraText(.subheadMedium)
            .foregroundStyle(Color.accent)
            .frame(minHeight: 44)
            .contentShape(.rect)
    }
}
