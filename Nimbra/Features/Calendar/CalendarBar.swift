import NimbraCore
import SwiftUI

/// The calendar's bar, where the mail's is: Today, a new event, and with Spaces the round
/// button that brings them out in a row, to see one's events alone. It has none of the mail's
/// folders.
struct CalendarBar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isOnToday: Bool
    let today: () -> Void
    let add: () -> Void
    @State private var showsSpaces = false
    @Namespace private var glass
    @AppStorage(SpaceButtonSide.key) private var side = SpaceButtonSide.byDefault

    private static let glyph: CGFloat = 22

    var body: some View {
        GlassEffectContainer(spacing: TabBarGeometry.gap / 2) {
            HStack(spacing: TabBarGeometry.gap) {
                if app.hasSpaces, side == .left { spaces }
                if showsSpaces { folded } else { pill }
                if app.hasSpaces, side == .right { spaces }
            }
        }
        .frame(height: TabBarGeometry.height)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.selection, trigger: app.calendar.space)
        .accessibilityAction(.escape) { fold() }
    }

    // MARK: Today and +

    private var pill: some View {
        HStack(spacing: 0) {
            Button(action: today) {
                Text("Today")
                    .nimbraText(.subheadMedium)
                    .lineLimit(1)
                    .foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background { if isOnToday { Capsule().fill(Color.surfaceSelected) } }
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOnToday ? .isSelected : [])
            Button(action: add) {
                Icon(.plus, size: Self.glyph)
                    .foregroundStyle(Color.textPrimary)
                    .frame(width: 64)
                    .frame(maxHeight: .infinity)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("New event"))
        }
        .padding(TabBarGeometry.inset)
        .glassEffect(.regular.interactive(), in: .capsule)
        .glassEffectID("pill", in: glass)
    }

    /// The calendar's icon while the Spaces are out: a tap puts them back.
    private var folded: some View {
        Button(action: fold) {
            Icon(.calendar, size: 24)
                .foregroundStyle(Color.textPrimary)
                .frame(width: TabBarGeometry.height, height: TabBarGeometry.height)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("pill", in: glass)
        .accessibilityLabel(Text("Close"))
    }

    // MARK: Spaces

    @ViewBuilder
    private var spaces: some View {
        if showsSpaces { row } else { round }
    }

    private var shown: NimbraCore.Space? { app.spaces.first { $0.id == app.calendar.space } }

    private var round: some View {
        let tint = SpaceTint(shown?.color)
        return Button {
            withAnimation(motion) { showsSpaces = true }
        } label: {
            glyph(shown)
                .foregroundStyle(tint.onFill)
                .frame(width: TabBarGeometry.circle.width, height: TabBarGeometry.circle.width)
                .background(tint.color, in: .circle)
                .frame(width: TabBarGeometry.height, height: TabBarGeometry.height)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
        .glassEffectID("spaces", in: glass)
        .accessibilityLabel(Text("Spaces"))
        .accessibilityValue(name(shown))
    }

    /// Every Space together, then each one.
    private var row: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 2) {
                    item(nil)
                    ForEach(app.spaces, id: \.id) { item($0) }
                }
                .padding(TabBarGeometry.inset)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .onAppear { proxy.scrollTo(app.calendar.space ?? "", anchor: .center) }
        }
        .frame(maxWidth: .infinity)
        .clipShape(.capsule)
        .glassEffect(.regular, in: .capsule)
        .glassEffectID("spaces", in: glass)
    }

    private func item(_ space: NimbraCore.Space?) -> some View {
        let isShown = space?.id == app.calendar.space
        return Button {
            app.showCalendarSpace(space?.id)
            fold()
        } label: {
            HStack(spacing: 7) {
                glyph(space)
                if isShown {
                    name(space).nimbraText(.subheadMedium).lineLimit(1).fixedSize()
                }
            }
            .foregroundStyle(Color.textPrimary)
            .padding(.horizontal, 15)
            .frame(minWidth: 52, maxHeight: .infinity)
            .background { if isShown { Capsule().fill(SpaceTint(space?.color).color.opacity(0.36)) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .id(space?.id ?? "")
        .accessibilityLabel(name(space))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }

    @ViewBuilder
    private func glyph(_ space: NimbraCore.Space?) -> some View {
        if let space { SpaceGlyph(space, size: Self.glyph) } else { Icon(.layers, size: Self.glyph) }
    }

    private func name(_ space: NimbraCore.Space?) -> Text {
        space.map { Text(verbatim: $0.name) } ?? Text("All Spaces")
    }

    private func fold() { withAnimation(motion) { showsSpaces = false } }

    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.78) }
}
