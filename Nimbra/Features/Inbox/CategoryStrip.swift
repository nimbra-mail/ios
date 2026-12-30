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
    @State private var position = ScrollPosition(edge: .leading)
    @State private var widths = Widths(strip: 0, screen: 0)
    /// Where the middle of the box shown is in the strip.
    @State private var shownMiddle: CGFloat?
    @State private var hasRevealed = false

    private struct Aim: Equatable {
        let middle: CGFloat?
        let widths: Widths
    }

    private nonisolated struct Widths: Equatable {
        let strip: CGFloat
        let screen: CGFloat
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView(.horizontal) {
                CategoryStripLayout(room: geometry.size.width - 2 * FloatingChrome.margin, margin: FloatingChrome.margin) {
                    cell(nil)
                    ForEach(app.inboxSplits) { cell($0) }
                }
                .frame(height: metrics.touchHeight(folded: isFolded))
                .padding(.horizontal, FloatingChrome.margin)
                .coordinateSpace(.named(Self.space))
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .scrollPosition($position)
            // Folding, the text size and the counts change the strip's width.
            .onScrollGeometryChange(for: Widths.self) { Widths(strip: $0.contentSize.width, screen: $0.containerSize.width) } action: { _, new in
                widths = new
            }
            .task(id: Aim(middle: shownMiddle, widths: widths)) { await reveal() }
        }
        .frame(height: metrics.touchHeight(folded: isFolded))
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.3), value: app.shownSplit)
    }

    /// Brings the box shown to the middle, or as near as the strip goes. Not a
    /// `ScrollViewReader`: while the strip unfolds, it aims at where the box was.
    private func reveal() async {
        guard let shownMiddle, widths.screen > 0 else { return }
        let isFirst = !hasRevealed
        // Once the widths have settled: a strip still narrow would stop it short.
        if !isFirst { try? await Task.sleep(for: .milliseconds(50)) }
        guard !Task.isCancelled else { return }
        hasRevealed = true
        let x = max(0, min(shownMiddle - widths.screen / 2, widths.strip - widths.screen))
        withAnimation(reduceMotion || isFirst ? nil : .smooth(duration: 0.3)) { position.scrollTo(x: x) }
    }

    private nonisolated static let space = "strip"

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
                Text(title)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(isSelected ? Color.textPrimary : Color.textSecondary)
                    .fixedSize()
                    .scaleEffect(metrics.textScale(folded: isFolded))
                    .opacity(isFolded && !isSelected ? 0 : 1)
                Text(verbatim: unread > 99 ? "99+" : unread.formatted())
                    .nimbraText(.subheadMedium)
                    .monospacedDigit()
                    .foregroundStyle(Color.textPrimary)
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
            .padding(.vertical, CategoryStripMetrics.touchMargin)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGFloat?.self) { isSelected ? $0.frame(in: .named(Self.space)).midX : nil } action: { middle in
            if let middle { shownMiddle = middle }
        }
        .accessibilityLabel(Text(title))
        .accessibilityValue(unread > 0 ? Text("\(unread) unread") : Text(verbatim: ""))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
