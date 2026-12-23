import SwiftUI

/// The kit's iOS/Seal: what a message's protection came to, a key's trust, or what a message
/// being written asks for. Its words always say it, never the colour alone.
struct SealChip: View {
    let text: String
    let tone: SealTone
    var icon: NimbraIcon?

    var body: some View {
        HStack(spacing: 5) {
            Icon(icon ?? tone.icon, size: 14)
            Text(verbatim: text)
                .nimbraText(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(tone.color)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .padding(.vertical, 4)
        .background(tone.fill, in: .rect(cornerRadius: 12))
        .contentShape(.rect(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}

extension SealTone {
    /// The tone's glyph: a check only ever on what is verified.
    var icon: NimbraIcon {
        switch self {
        case .verified: .shieldCheck
        case .encrypted, .accent: .lock
        case .warning: .shieldAlert
        case .danger: .shieldX
        case .neutral: .shield
        }
    }

    var color: Color {
        switch self {
        case .verified: .accentMint
        case .encrypted: .accentSky
        case .warning: .accentAmber
        case .danger: .accentRose
        case .accent: .accent
        case .neutral: .textSecondary
        }
    }

    /// The tone behind the glyph and the words.
    var fill: Color { color.opacity(self == .neutral ? 0.10 : 0.14) }
}

#Preview {
    VStack(alignment: .leading, spacing: 8) {
        ForEach(Seal.allCases, id: \.self) { SealChip(text: $0.title, tone: $0.tone) }
    }
    .padding()
}
