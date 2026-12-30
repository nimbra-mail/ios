import SwiftUI

/// The boxes the inbox is divided in, All first: each one's icon over its name and unread
/// count. Folded, once the list scrolls under it, one line: the icons and counts, and the
/// name of the box shown. It scrolls sideways only when the boxes do not fit.
struct CategoryStrip: View {
    let isFolded: Bool
    let metrics: CategoryStripMetrics
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    CategoryStripLayout(room: geometry.size.width - 2 * FloatingChrome.margin, margin: FloatingChrome.margin) {
                        cell(nil)
                        ForEach(app.inboxSplits) { cell($0) }
                    }
                    .frame(height: metrics.height(folded: isFolded))
                    .padding(.horizontal, FloatingChrome.margin)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                // The box shown stays in sight.
                .onChange(of: app.shownSplit, initial: true) { reveal(proxy) }
                .onChange(of: isFolded) { reveal(proxy) }
            }
        }
        .frame(height: metrics.height(folded: isFolded))
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.3), value: app.shownSplit)
    }

    private func reveal(_ proxy: ScrollViewProxy) {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            proxy.scrollTo(Self.id(app.shownSplit), anchor: .center)
        }
    }

    private static func id(_ category: SplitCategory?) -> String { category?.rawValue ?? "all" }

    /// A category, or (nil) the whole inbox.
    private func cell(_ category: SplitCategory?) -> some View {
        let isSelected = category == app.shownSplit
        let unread = app.unreadCount(category)
        let title = category?.title ?? "All"
        return Button {
            Task { await app.selectSplit(category) }
        } label: {
            CategoryCellLayout(isFolded: isFolded, isSelected: isSelected, metrics: metrics) {
                Icon(category?.icon ?? .inbox, size: CategoryStripMetrics.iconSize)
                    .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                    .opacity(unread == 0 && !isSelected ? 0.6 : 1)
                Text(title)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                    .fixedSize()
                    .scaleEffect(metrics.textScale(folded: isFolded))
                    .opacity(isFolded && !isSelected ? 0 : 1)
                Text(verbatim: unread > 99 ? "99+" : unread.formatted())
                    .nimbraText(.subheadMedium)
                    .monospacedDigit()
                    .foregroundStyle(category?.isForemost == true ? Color.accent : Color.textPrimary)
                    .fixedSize()
                    .scaleEffect(metrics.textScale(folded: isFolded))
                    .opacity(unread == 0 ? 0 : 1)
                    .layoutValue(key: CategoryCellLayout.IsAbsent.self, value: unread == 0)
            }
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: isFolded ? metrics.folded / 2 : 16, style: .continuous)
                        .fill(Color.surfaceHover)
                        .matchedGeometryEffect(id: "shown", in: selection)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .id(Self.id(category))
        .accessibilityLabel(Text(title))
        .accessibilityValue(unread > 0 ? Text("\(unread) unread") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
