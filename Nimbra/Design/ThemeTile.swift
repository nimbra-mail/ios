import SwiftUI

/// Kit · iOS/Theme Tile: a theme's colours (`ThemeColors`) as a small picture of its light
/// and dark sides, its name under it, the accent ring around the one picked. Settings ›
/// Appearance › Colors lays six of them out, three to a row.
struct ThemeTile: View {
    let colors: ThemeColors
    /// The sides shown, light then dark: both while Theme follows the iPhone, else the
    /// one it keeps (as the Mac's tiles).
    let sides: [Bool]
    let isSelected: Bool
    let action: () -> Void

    private let radius: CGFloat = 12

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                HStack(spacing: 0) {
                    ForEach(sides, id: \.self) { side(dark: $0) }
                }
                .frame(height: 70)
                .clipShape(.rect(cornerRadius: radius))
                .overlay { ring }
                Text(verbatim: colors.name)
                    .nimbraText(.footnote)
                    .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                    .lineLimit(1)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: colors.name))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The accent, 2 pt inside, on the one picked; else a hairline just outside, so it
    /// shows on light and dark sides alike.
    @ViewBuilder
    private var ring: some View {
        if isSelected {
            RoundedRectangle(cornerRadius: radius).strokeBorder(Color.accent, lineWidth: 2)
        } else {
            RoundedRectangle(cornerRadius: radius + 0.5).stroke(Color.borderStrong, lineWidth: 1).padding(-0.5)
        }
    }

    /// One side: the list's colour, the accent, secondary text and two hairlines.
    private func side(dark: Bool) -> some View {
        let values = colors.values(dark: dark)
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let line = Color(uiColor: UIColor.borderStrong.resolvedColor(with: traits))
        return VStack(alignment: .leading, spacing: 5) {
            Capsule().fill(Color(uiColor: UIColor(rgb: values.accents.violet))).frame(width: 22, height: 6)
            Capsule().fill(Color(uiColor: UIColor(rgb: values.text.secondary))).frame(width: 34, height: 4)
            Capsule().fill(line).frame(width: 40, height: 3)
            Capsule().fill(line).frame(width: 28, height: 3)
        }
        .padding(.top, 10)
        .padding(.leading, 9)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(uiColor: UIColor(rgb: values.list)))
    }
}
