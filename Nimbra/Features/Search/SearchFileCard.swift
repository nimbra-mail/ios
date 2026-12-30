import SwiftUI

/// A file as Search shows it: a page (or a picture) with its kind on it, its name and who it
/// is from. The page is drawn, not the file's own: nothing is downloaded to show it.
struct SearchFileCard: View {
    @Environment(AppModel.self) private var app
    let file: FoundFile
    let isOpening: Bool
    /// The page's height: its width is the space it is given.
    var height: CGFloat = 104

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            page
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: file.title)
                    .nimbraText(.footnote)
                    .foregroundStyle(Color.textPrimary)
                Text(verbatim: sender)
                    .nimbraText(.caption)
                    .foregroundStyle(Color.textTertiary)
            }
            .lineLimit(1)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [file.attachment.name, sender].joined(separator: ", ")))
    }

    private var sender: String {
        app.isOwnAddress(file.from.email) ? String(localized: "Me") : file.from.firstName
    }

    private var page: some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(file.isImage ? Color.accentSky.opacity(0.18) : Color.surfaceHover)
            .strokeBorder(Color.borderSubtle)
            .frame(height: height)
            .overlay(alignment: .top) {
                if file.isImage {
                    Icon(.image, size: 26)
                        .foregroundStyle(Color.accentSky)
                        .padding(.top, height * 0.26)
                } else {
                    lines
                }
            }
            .overlay(alignment: .bottomLeading) {
                Text(verbatim: file.attachment.kind.prefix(5).uppercased())
                    .font(NimbraTextStyle.caption.font.weight(.semibold))
                    .foregroundStyle(Color.onAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(file.isImage ? Color.accentSky : Color.accentRose, in: .rect(cornerRadius: 6))
                    .padding(8)
            }
            .overlay {
                if isOpening {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.bgList.opacity(0.7), in: .rect(cornerRadius: 12))
                }
            }
    }

    private var lines: some View {
        GeometryReader { space in
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array([0.55, 1, 1, 0.8].enumerated()), id: \.offset) { index, part in
                    Capsule()
                        .fill(Color.textTertiary.opacity(index == 0 ? 0.55 : 0.25))
                        .frame(width: space.size.width * part, height: 4)
                }
            }
        }
        .padding(12)
    }
}

/// A file of the shelf or its page: a tap opens it in Quick Look, holding it offers its mail.
struct SearchFileButton<Label: View>: View {
    let file: FoundFile
    let open: (FoundFile) -> Void
    let showMail: (FoundFile) -> Void
    @ViewBuilder let label: Label

    var body: some View {
        Button { open(file) } label: { label }
            .buttonStyle(.plain)
            .contextMenu {
                Button { open(file) } label: { SwiftUI.Label { Text("Quick Look") } icon: { Icon(.eye) } }
                Button { showMail(file) } label: { SwiftUI.Label { Text("Show the email") } icon: { Icon(.mail) } }
            }
            .accessibilityHint(Text("Opens the file"))
            .accessibilityAction(named: Text("Show the email")) { showMail(file) }
    }
}
