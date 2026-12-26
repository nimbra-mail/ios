import NimbraCore
import SwiftUI

/// Settings › Filters: each account's filters, in the order they run, and New filter under
/// them. A tap opens one; a swipe deletes it, with Undo.
struct FiltersView: View {
    @Environment(AppModel.self) private var app
    /// The row swiped open, by account and filter.
    @State private var openRow: String?

    var body: some View {
        SettingsScreen(title: Text("Filters")) {
            GroupFootnote("Sort new mail as it arrives.")
            ForEach(app.accounts) { account in
                if app.accounts.count > 1 { SectionHeader("\(account.name.uppercased())") }
                GroupCard {
                    let filters = app.filters[account.id] ?? []
                    ForEach(Array(filters.enumerated()), id: \.element.id) { index, filter in
                        row(filter, in: account, divider: index > 0)
                    }
                    NavigationLink(value: SettingsRoute.filter(account.id, nil)) {
                        ListRow(Text("New filter"), icon: .plus, titleColor: .accent, divider: !filters.isEmpty)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(app.accounts.count > 1 ? Text(verbatim: account.name) : Text(verbatim: ""))
                }
            }
            if app.filterCount == 0 {
                GroupFootnote("To make one, choose Filter messages like this in a message’s ⋯ menu, or New filter.")
            }
            GroupFootnote("Mail that arrives while Nimbra is closed is sorted the next time you open it. Filters are kept on this device.")
        }
        .animation(.smooth(duration: 0.25), value: app.filters)
        .task { await app.loadAllFilters() }
    }

    private func row(_ filter: MailFilter, in account: Account, divider: Bool) -> some View {
        NavigationLink(value: SettingsRoute.filter(account.id, filter.id)) {
            FilterRow(
                title: FilterWords.title(filter.query),
                detail: FilterWords.does(filter, names: app.labelNames(account.id)),
                isBroken: app.hasLostPlace(filter.labelIds + [filter.moveTo].compactMap(\.self), in: account.id),
                divider: divider
            )
        }
        .buttonStyle(.plain)
        // Opaque over the buttons as it slides: the card's own fill on the sheet's.
        .background(Color.surfaceHover)
        .background(Color.surfaceRaised)
        .swipeRow(
            id: "\(account.id) \(filter.id)",
            openRow: $openRow,
            trailing: [
                SwipeAction(id: "delete", icon: .trash, title: "Delete", accessibilityName: "Delete", role: .destructive) {
                    Task { await app.deleteFilter(filter.id, in: account.id) }
                },
            ],
            fullSwipeTrailing: true
        )
    }
}

/// A filter in the list: what it looks for, what it does, and that a label it needs is gone.
private struct FilterRow: View {
    let title: String
    let detail: String
    let isBroken: Bool
    let divider: Bool

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .nimbraText(.body)
                    .foregroundStyle(Color.textPrimary)
                if !detail.isEmpty {
                    Text(verbatim: detail)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textTertiary)
                }
                if isBroken {
                    Text("That label or folder is gone. Edit the filter to pick another.")
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.accentRose)
                }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            ListRowChevron()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 63)
        .contentShape(.rect)
        .overlay(alignment: .top) {
            if divider { VStack(spacing: 0) { Divider().overlay(Color.borderSubtle) } }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    NavigationStack { FiltersView() }
        .environment(AppModel.sample())
}
