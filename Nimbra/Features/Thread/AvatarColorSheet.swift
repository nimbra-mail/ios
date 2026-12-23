import SwiftUI

/// Avatar color, from the sender's menu in a message's details, as in the Mac's message
/// menu: the colour behind their initials wherever they show (the account's own on the
/// user's mail). Each swatch is kept as it is tapped; the avatar shows it.
struct AvatarColorSheet: View {
    let message: Message
    @Environment(AppModel.self) private var app
    @State private var height: CGFloat = 320

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Avatar color")
                    .nimbraText(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                SenderAvatar(person: message.from, authenticity: message.authenticity, ownCopy: message.ownCopy, size: 64)
                Text(verbatim: message.from.name.isEmpty ? message.from.email : message.from.name)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                GroupCard { swatches }
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 24)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.surfaceRaised)
    }

    private var swatches: some View {
        let vouched = message.ownCopy || message.authenticity == .pass
        let address = app.avatarColorAddress(message.from.email, vouched: vouched)
        return AvatarColorSwatches(address: address)
    }
}

/// The colours to pick from behind the initials of `address`, the one it has ringed.
struct AvatarColorSwatches: View {
    let address: String
    @Environment(AppModel.self) private var app

    var body: some View {
        ColorSwatches(palette: app.palette, selection: app.avatarColors.of(address)) { color in
            Task { await app.setAvatarColor(address, color) }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .onAppear { app.avatarColors.show(address) }
    }
}
