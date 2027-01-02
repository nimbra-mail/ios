import SwiftUI

/// The kit's List Row: a grouped list row (Settings, pickers). An optional 20 pt icon in the
/// accent, the title in Body, then what is on the right (a value, a switch, a check or a
/// chevron). A hairline above every row but the first of its group.
struct ListRow<Trailing: View>: View {
    let icon: NimbraIcon?
    let title: Text
    /// A line under the title, saying more.
    let detail: Text?
    let titleColor: Color
    let iconColor: Color
    let divider: Bool
    /// The icon's slot, when the row sits among account rows (Add account): the avatars'
    /// width, so the glyph shares their centre line and the title starts with their names.
    let iconSlot: CGFloat?
    let trailing: Trailing

    init(
        _ title: Text, detail: Text? = nil, icon: NimbraIcon? = nil, titleColor: Color = .textPrimary, iconColor: Color = .accent,
        divider: Bool = true, iconSlot: CGFloat? = nil, @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.iconSlot = iconSlot
        self.title = title
        self.detail = detail
        self.icon = icon
        self.titleColor = titleColor
        self.iconColor = iconColor
        self.divider = divider
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 12) {
            if let icon {
                Icon(icon).foregroundStyle(iconColor)
                    .frame(width: iconSlot)
            }
            VStack(alignment: .leading, spacing: 2) {
                title
                    .nimbraText(.body)
                    .foregroundStyle(titleColor)
                if let detail {
                    detail
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 50)
        .contentShape(.rect)
        .overlay(alignment: .top) {
            if divider { Divider().overlay(Color.borderSubtle) }
        }
    }
}

/// A List Row's value on the right, in Subhead.
struct ListRowValue: View {
    let text: Text

    init(_ text: Text) { self.text = text }

    var body: some View {
        text
            .nimbraText(.subhead)
            .foregroundStyle(Color.textTertiary)
            .lineLimit(1)
    }
}

/// The chevron that ends a List Row that opens a screen.
struct ListRowChevron: View {
    var body: some View {
        Icon(.next, size: 16).foregroundStyle(Color.textFaint)
    }
}
