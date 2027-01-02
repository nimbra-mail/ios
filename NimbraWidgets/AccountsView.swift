import SwiftUI
import WidgetKit

/// Each account, or each Space, with its unread mail: one column in a small widget, two in a medium one once
/// they need them. What has no room is counted in the last place.
struct AccountsView: View {
    let accounts: [WidgetSnapshot.Account]
    /// They are Spaces.
    let isSpaces: Bool
    let space: String?
    @Environment(\.widgetFamily) private var family

    /// How many a column has room for: a small widget has no heading.
    private var rows: Int { family == .systemSmall ? 5 : 4 }
    private var room: Int { family == .systemSmall || accounts.count <= rows ? rows : 2 * rows }

    private var shown: [WidgetSnapshot.Account] {
        accounts.count > room ? Array(accounts.prefix(room - 1)) : accounts
    }

    private var columns: [[WidgetSnapshot.Account]] {
        let length = accounts.count <= rows || family == .systemSmall ? rows : (min(accounts.count, room) + 1) / 2
        return stride(from: 0, to: shown.count, by: length).map { Array(shown[$0..<min($0 + length, shown.count)]) }
    }

    var body: some View {
        let columns = columns
        VStack(alignment: .leading, spacing: 10) {
            if family != .systemSmall { WidgetHeading(title: isSpaces ? "Spaces" : "Accounts", space: space) }
            HStack(alignment: .top, spacing: 24) {
                ForEach(columns.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 9) {
                        ForEach(columns[index]) { account in
                            Opens(isSpaces ? .space(account.id) : .account(account.id)) { AccountLine(account: account) }
                        }
                        if index == columns.count - 1, shown.count < accounts.count {
                            Text(verbatim: "+\(accounts.count - shown.count)")
                                .font(.nimbra(13))
                                .foregroundStyle(Ink.second)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct AccountLine: View {
    let account: WidgetSnapshot.Account

    var body: some View {
        HStack(spacing: 7) {
            AccountLetter(account: account)
            Text(verbatim: account.short)
                .foregroundStyle(Ink.first)
            Spacer(minLength: 4)
            Text(account.unread, format: .number)
                .font(.nimbra(13, bold: account.unread > 0))
                .monospacedDigit()
                .foregroundStyle(account.unread > 0 ? Ink.first : Ink.third)
                .contentTransition(.numericText())
        }
        .font(.nimbra(13))
        .lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(account.name), \(String(localized: "\(account.unread) unread"))"))
    }
}

/// An account's letter in a ring of its colour: the letter is left where iOS draws every
/// colour the same. A Space with an icon has it there.
struct AccountLetter: View {
    let account: WidgetSnapshot.Account
    var size: CGFloat = 18
    @Environment(\.widgetRenderingMode) private var mode

    /// Those a Space can have (`SpaceIcon`); its letter for a newer one.
    private static let icons: Set = [
        "house", "briefcase", "user", "users", "heart", "star", "rocket", "code", "book-open", "sparkles", "layers", "zap", "mail", "palette",
    ]

    var body: some View {
        let ring = mode == .fullColor ? account.color.flatMap(Color.init(hex:)) ?? Ink.accent : .white.opacity(0.7)
        Group {
            if let icon = account.icon, Self.icons.contains(icon) {
                Image(icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.56, height: size * 0.56)
            } else {
                Text(verbatim: account.letter)
                    .font(.custom("Geist-SemiBold", fixedSize: (size * 0.56).rounded()))
            }
        }
        .foregroundStyle(Ink.first)
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(ring, lineWidth: 1.5))
        .accessibilityHidden(true)
    }
}
