import SwiftUI

/// The last searches made on this device, in a row over the field while it is ready to type
/// in and empty. Holding one removes it; Clear, last, removes them all.
struct SearchRecents: View {
    @Environment(AppModel.self) private var app
    let run: (RecentSearch) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(app.shownRecentSearches, id: \.key) { search in
                    Button { run(search) } label: {
                        ChipLabel(title: Text(verbatim: search.title), icon: .clock, isSelected: false)
                            .lineLimit(1)
                            .frame(maxWidth: 260, minHeight: 44)
                            .fixedSize()
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) { app.forgetSearch(search) } label: { Text("Remove") }
                    }
                    .accessibilityAction(named: Text("Remove")) { app.forgetSearch(search) }
                }
                Button { app.forgetRecentSearches() } label: {
                    Text("Clear")
                        .nimbraText(.subheadMedium)
                        .foregroundStyle(Color.accent)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Clear recent searches"))
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .animation(.smooth, value: app.shownRecentSearches)
    }
}
