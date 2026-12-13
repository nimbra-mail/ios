import SwiftUI

/// The kit's iPad/Sidebar Row: an icon (or an account's avatar), the name and the count.
/// Selected, it sits on surface/selected with the accent for the icon, name and count (an
/// account's colour in its place, `accountTint`); otherwise the primary text color, the
/// count tertiary.
struct SidebarRow<Leading: View>: View {
    let title: Text
    var count = 0
    var isSelected = false
    let action: () -> Void
    @ViewBuilder let leading: () -> Leading
    @Environment(\.accountTint) private var accountTint
    @Environment(\.colorScheme) private var colorScheme

    private var accent: Color { accountTint ?? .accent }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                leading()
                    .foregroundStyle(isSelected ? accent : Color.textPrimary)
                title
                    .nimbraText(.body)
                    .foregroundStyle(isSelected ? accent : Color.textPrimary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if count > 0 {
                    Text(count, format: .number)
                        .nimbraText(.subhead)
                        .foregroundStyle(isSelected ? accent : Color.textTertiary)
                }
            }
            .padding(.leading, 12)
            .padding(.trailing, 14)
            .padding(.vertical, 10)
            .background {
                if isSelected { RoundedRectangle(cornerRadius: 12).fill(Color.selected(tint: accountTint, in: colorScheme)) }
            }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

extension SidebarRow where Leading == Icon {
    /// A row with a kit icon.
    init(icon: NimbraIcon, title: Text, count: Int = 0, isSelected: Bool = false, action: @escaping () -> Void) {
        self.init(title: title, count: count, isSelected: isSelected, action: action) { Icon(icon) }
    }
}
