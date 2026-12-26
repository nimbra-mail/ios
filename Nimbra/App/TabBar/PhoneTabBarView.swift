import NimbraCore
import SwiftUI

/// The phone's bar: Inbox, Mailboxes and Compose in one glass pill, and the round Space
/// button beside it, the glyph of the Space shown on its wash. A tap on the button folds
/// the tabs into the open one's icon while the Spaces come out of the button in a row;
/// pressing it and sliding picks one in a single movement; holding it still, or a Space in
/// the row, opens its menu. Without Spaces, the tabs alone.
///
/// Both shapes stay where they are and change size, so the glass moves between them by
/// itself, in one container. Everything in them is placed by `TabBarGeometry` and
/// `SpaceRow`, measured from the side reading starts on: the views themselves are laid out
/// left to right, and each place is mirrored for a right-to-left language.
struct PhoneTabBarView: View {
    let bar: PhoneTabBar
    let tab: AppTab
    /// Off where the sidebar has the Spaces.
    let showsSpaces: Bool
    /// The tabs without their names (Figma: Duo/Tab Bar · Compact).
    let isIconOnly: Bool
    /// A tab tapped, also the open one.
    let choose: (AppTab) -> Void
    let compose: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.layoutDirection) private var direction
    @State private var editing: SpaceSheetMode?
    @State private var deleting: NimbraCore.Space?
    /// Each Space's name as wide as it is drawn, by Space id.
    @State private var nameWidths: [String: CGFloat] = [:]
    /// A finger is moving on the Spaces: false again also when the system takes it away.
    @GestureState private var isDragging = false
    /// The Space VoiceOver is on, brought into view.
    @AccessibilityFocusState private var focused: String?

    private static let space = "PhoneTabBar"
    private static let glyphSize: CGFloat = 22
    /// A tab's icon over its name, and alone in the folded circle.
    private static let tabIconSize: CGFloat = 22
    private static let foldedIconSize: CGFloat = 24
    /// How far the icon and its name sit from the pill's middle.
    private static let iconLift: CGFloat = 7.5
    private static let labelDrop: CGFloat = 12.5
    /// Around an unread dot, in the page's colour.
    private static let dotRing: CGFloat = 1.5

    var body: some View {
        GeometryReader { proxy in
            shapes(width: proxy.size.width)
                .onChange(of: content(width: proxy.size.width), initial: true) { _, content in
                    bar.update(content)
                }
        }
        .frame(height: TabBarGeometry.height)
        .coordinateSpace(.named(Self.space))
        .background { names }
        // Laid out by hand (see above).
        .environment(\.layoutDirection, .leftToRight)
        // The shapes keep the system bar's height, so what is in them grows only so far.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.selection, trigger: bar.ticks)
        .accessibilityAction(.escape) { bar.fold() }
        .onChange(of: isDragging) { _, dragging in
            // Does nothing after a finger that lifted.
            if !dragging { bar.dragCancelled() }
        }
        .onChange(of: focused) { _, id in
            guard let id, let index = spaces.firstIndex(where: { $0.id == id }) else { return }
            bar.reveal(index)
        }
        // A Space made with +, or shown from elsewhere, is seen in the row first.
        .onChange(of: app.activeSpace) { bar.foldSoon() }
        .spaceEditing($editing, deleting: $deleting)
    }

    private var spaces: [NimbraCore.Space] { showsSpaces ? app.spaces : [] }

    private var isRTL: Bool { direction == .rightToLeft }

    private func content(width: CGFloat) -> PhoneTabBar.Content {
        let spaces = spaces
        return PhoneTabBar.Content(
            width: width,
            names: spaces.map { nameWidths[$0.id] ?? 0 },
            current: spaces.firstIndex { $0.id == app.activeSpace } ?? 0
        )
    }

    /// `span` from the left of `container`.
    private func placed(_ span: BarSpan, in container: CGFloat) -> BarSpan {
        isRTL ? span.mirrored(in: container) : span
    }

    // MARK: The two shapes

    private func shapes(width: CGFloat) -> some View {
        let geometry = TabBarGeometry(width: width, hasSpaces: !spaces.isEmpty)
        // Close enough only when the spring brings them together.
        return GlassEffectContainer(spacing: TabBarGeometry.gap / 2) {
            BarMorph(progress: bar.isOpen ? 1 : 0) { motion in
                ZStack(alignment: .topLeading) {
                    tabsShape(geometry, motion.progress)
                    if geometry.hasSpaces {
                        spacesShape(geometry, motion.progress)
                    }
                }
                .frame(width: width, height: TabBarGeometry.height, alignment: .topLeading)
            }
        }
    }

    // MARK: Tabs

    private func tabsShape(_ geometry: TabBarGeometry, _ progress: CGFloat) -> some View {
        let span = geometry.tabs(progress)
        let items = TabBarItem.allCases
        let open = items.firstIndex(of: .tab(tab)) ?? 0
        return ZStack(alignment: .topLeading) {
            // The open tab's highlight, sliding to the next.
            BarMorph(progress: bar.isOpen ? 1 : 0, x: CGFloat(open)) { motion in
                let highlight = placed(geometry.highlight(motion.x, of: items.count, motion.progress), in: span.width)
                Capsule()
                    .fill(Color.surfaceSelected)
                    .frame(width: highlight.width, height: TabBarGeometry.height - 2 * TabBarGeometry.inset)
                    .offset(x: highlight.x, y: TabBarGeometry.inset)
                    .opacity(TabBarGeometry.early(motion.progress))
            }
            .animation(PhoneTabBar.highlightAnimation, value: tab)
            ForEach(Array(items.enumerated()), id: \.element) { index, item in
                let place = placed(geometry.tab(index, of: items.count, progress), in: span.width)
                tabButton(item, isOpen: index == open, width: place.width, progress)
                    .offset(x: place.x)
            }
        }
        .frame(width: span.width, height: TabBarGeometry.height, alignment: .topLeading)
        .clipShape(.capsule)
        .contentShape(.capsule)
        .glassEffect(.regular.interactive(), in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isTabBar)
        .offset(x: placed(span, in: geometry.width).x)
    }

    private func tabButton(_ item: TabBarItem, isOpen: Bool, width: CGFloat, _ progress: CGFloat) -> some View {
        let labelled = isIconOnly ? 0 : TabBarGeometry.early(progress)
        // Folded, only the open tab is left, and brings the others back.
        let isFolded = bar.isOpen
        return Button {
            if bar.isOpen {
                bar.fold()
            } else {
                switch item {
                case .tab(let tab): choose(tab)
                case .compose: compose()
                }
            }
        } label: {
            ZStack {
                Icon(item.icon, size: Self.tabIconSize + (Self.foldedIconSize - Self.tabIconSize) * TabBarGeometry.unit(progress))
                    .offset(y: isIconOnly ? 0 : -Self.iconLift * (1 - TabBarGeometry.unit(progress)))
                if !isIconOnly {
                    item.title
                        .nimbraText(.tab)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .environment(\.layoutDirection, direction)
                        .padding(.horizontal, 2)
                        .offset(y: Self.labelDrop)
                        .opacity(labelled)
                }
            }
            .foregroundStyle(isOpen ? Color.accent : Color.textPrimary)
            .frame(width: width, height: TabBarGeometry.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .opacity(isOpen ? 1 : TabBarGeometry.early(progress))
        .allowsHitTesting(isOpen || !isFolded)
        .accessibilityLabel(isFolded ? Text("Show tabs", comment: "The bar with the Spaces open: VoiceOver on the folded tabs' one icon, which brings the tabs back.") : item.title)
        .accessibilityAddTraits(isOpen && !isFolded ? .isSelected : [])
        .accessibilityHidden(isFolded && !isOpen)
        .accessibilityShowsLargeContentViewer {
            Label { item.title } icon: { Image(item.icon.rawValue) }
        }
    }

    // MARK: Spaces

    private func spacesShape(_ geometry: TabBarGeometry, _ progress: CGFloat) -> some View {
        let span = geometry.spaces(progress)
        let late = TabBarGeometry.late(progress)
        // What the Spaces scroll in: all of the button, then all but +.
        let list = BarSpan(x: 0, width: max(0, span.width - SpaceRow.addWidth * TabBarGeometry.unit(progress)))
        let add = placed(BarSpan(x: span.width - SpaceRow.addWidth, width: SpaceRow.itemWidth), in: span.width)
        return ZStack(alignment: .topLeading) {
            spaceList(width: list.width)
                .mask { edges(width: list.width, late: late) }
                .offset(x: placed(list, in: span.width).x)
            addButton
                .opacity(late)
                .offset(x: add.x)
        }
        .frame(width: span.width, height: TabBarGeometry.height, alignment: .topLeading)
        .clipShape(.capsule)
        .contentShape(.capsule)
        .highPriorityGesture(drag(in: geometry))
        .glassEffect(.regular.interactive(), in: .capsule)
        .overlay(alignment: isRTL ? .topLeading : .topTrailing) {
            if othersUnread > 0 {
                unreadBadge.opacity(TabBarGeometry.early(progress))
            }
        }
        .accessibilityElement(children: .contain)
        .offset(x: placed(span, in: geometry.width).x)
    }

    private func spaceList(width: CGFloat) -> some View {
        let row = bar.row
        let named = bar.named
        return ZStack(alignment: .topLeading) {
            if row.items.indices.contains(named), spaces.indices.contains(named) {
                wash(row.items[named], tint: SpaceTint(spaces[named].color), in: width)
            }
            ForEach(Array(spaces.enumerated()), id: \.element.id) { index, space in
                // The row follows a change in the Spaces a moment later (`PhoneTabBar.update`).
                if row.items.indices.contains(index) {
                    item(space, at: index, open: row.items[index], isNamed: index == named, in: width)
                }
            }
        }
        .frame(width: width, height: TabBarGeometry.height, alignment: .topLeading)
    }

    /// The wash behind the Space named: the round button's, then the one sliding along the row.
    private func wash(_ open: BarSpan, tint: SpaceTint, in width: CGFloat) -> some View {
        let scroll = bar.scroll.shown
        return BarMorph(progress: bar.isOpen ? 1 : 0, x: open.x, width: open.width) { motion in
            let place = placed(SpaceRow.wash(BarSpan(x: motion.x, width: motion.width), scroll: scroll, motion.progress), in: width)
            Capsule()
                .fill(tint.wash)
                .frame(width: place.width, height: TabBarGeometry.height - 2 * TabBarGeometry.inset)
                .offset(x: place.x, y: TabBarGeometry.inset)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// A Space: the one shown is the round button, and travels to its place in the row; the
    /// others come out from under it.
    private func item(_ space: NimbraCore.Space, at index: Int, open: BarSpan, isNamed: Bool, in width: CGFloat) -> some View {
        let isOpen = bar.isOpen
        let isShown = index == bar.content.current
        let scroll = bar.scroll.shown
        let unread = app.spaceUnread(space)
        return BarMorph(progress: isOpen ? 1 : 0, x: open.x, width: open.width, emphasis: isNamed ? 1 : 0) { motion in
            let place = placed(SpaceRow.item(BarSpan(x: motion.x, width: motion.width), scroll: scroll, motion.progress), in: width)
            Button { tapped(space, at: index) } label: {
                spaceLabel(space, isNamed: isNamed, width: place.width, motion: motion, dot: unread == 0 ? .none : space.muted ? .muted : .unread)
            }
            .buttonStyle(.plain)
            .contentShape(.contextMenuPreview, .capsule)
            .contextMenu {
                SpaceMenu(space: space, editing: $editing, deleting: $deleting)
                    .environment(\.layoutDirection, direction)
            }
            .opacity(isShown ? 1 : TabBarGeometry.late(motion.progress))
            // Not one scrolled under + or out of the row.
            .allowsHitTesting(isOpen ? (0...width).contains(place.mid) : isShown)
            .accessibilityLabel(isOpen ? SpaceSwitcher.label(space, unread: unread) : buttonLabel(space))
            .accessibilityValue(isOpen ? Text(verbatim: "") : Text("Collapsed", comment: "The bar's Space button, closed: VoiceOver's state for a button that opens into a row of Spaces."))
            .accessibilityAddTraits(isOpen && isShown ? .isSelected : [])
            .accessibilityHidden(!isOpen && !isShown)
            .accessibilityFocused($focused, equals: space.id)
            .offset(x: place.x)
        }
        .zIndex(isShown ? 1 : 0)
    }

    /// The glyph, from the middle of the button to its place before the name.
    private func spaceLabel(_ space: NimbraCore.Space, isNamed: Bool, width: CGFloat, motion: BarMotion, dot: SpaceItem.Dot) -> some View {
        let opened = TabBarGeometry.unit(motion.progress)
        let late = TabBarGeometry.late(motion.progress)
        let named = TabBarGeometry.unit(motion.emphasis)
        let glyphMid = width / 2 + (SpaceRow.glyphMid - width / 2) * opened * named
        let slot = TabBarGeometry.height
        let glyph = placed(BarSpan(x: glyphMid - slot / 2, width: slot), in: width)
        let nameWidth = SpaceRow.nameWidth(nameWidths[space.id] ?? 0, view: bar.rowView)
        let name = placed(BarSpan(x: SpaceRow.nameStart, width: nameWidth), in: width)
        return ZStack(alignment: .topLeading) {
            SpaceGlyph(space, size: Self.glyphSize)
                .foregroundStyle(isNamed ? SpaceTint(space.color).ink : Color.textSecondary)
                .overlay(alignment: isRTL ? .topLeading : .topTrailing) {
                    if dot != .none {
                        unreadDot(dot == .muted ? Color.textFaint : Color.accent, size: 7)
                            .offset(x: isRTL ? -5.5 : 5.5, y: -6.5)
                            .opacity(late * (1 - named))
                    }
                }
                .frame(width: slot, height: slot)
                .offset(x: glyph.x)
            Text(verbatim: space.name)
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .environment(\.layoutDirection, direction)
                .frame(width: nameWidth, height: TabBarGeometry.height, alignment: isRTL ? .trailing : .leading)
                .offset(x: name.x)
                .opacity(late * named)
        }
        .frame(width: width, height: TabBarGeometry.height, alignment: .topLeading)
        .contentShape(.capsule)
    }

    private var addButton: some View {
        Button { editing = .new(shows: true) } label: {
            Icon(.plus, size: Self.glyphSize)
                .foregroundStyle(bar.slide?.target == .add ? Color.textPrimary : Color.textSecondary)
                .frame(width: SpaceRow.itemWidth, height: TabBarGeometry.height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(bar.isOpen)
        .accessibilityHidden(!bar.isOpen)
        .accessibilityLabel(Text("New Space", comment: "Spaces: the switcher's + button, and the title of its sheet."))
    }

    /// The row fades at an end with more Spaces behind it.
    private func edges(width: CGFloat, late: CGFloat) -> some View {
        let offset = bar.scroll.offset
        let before = TabBarGeometry.unit(offset / SpaceRow.edgeFade) * late
        let after = TabBarGeometry.unit((bar.scroll.limit - offset) / SpaceRow.edgeFade) * late
        let fade = min(0.5, SpaceRow.edgeFade / max(width, 1))
        return LinearGradient(
            stops: [
                .init(color: .black.opacity(1 - (isRTL ? after : before)), location: 0),
                .init(color: .black, location: fade),
                .init(color: .black, location: 1 - fade),
                .init(color: .black.opacity(1 - (isRTL ? before : after)), location: 1),
            ],
            startPoint: .leading, endPoint: .trailing
        )
    }

    /// Another Space, not muted, has unread mail.
    private var unreadBadge: some View {
        unreadDot(Color.accent, size: 10)
            .offset(x: isRTL ? 2.5 : -2.5, y: 0.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func unreadDot(_ color: Color, size: CGFloat) -> some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
            .padding(Self.dotRing)
            .background(Circle().fill(Color.bgList))
    }

    private var othersUnread: Int {
        spaces.filter { !$0.muted }.reduce(0) { $0 + app.spaceUnread($1) }
    }

    private func buttonLabel(_ space: NimbraCore.Space) -> Text {
        let unread = othersUnread
        return unread == 0
            ? Text("Spaces, \(space.name)", comment: "Spaces: VoiceOver on the bar's Space button; the Space shown.")
            : Text("Spaces, \(space.name), \(unread) unread in other Spaces", comment: "Spaces: VoiceOver on the bar's Space button; the Space shown, and the unread mail of the others.")
    }

    /// The names as they are drawn, only to know how wide they are.
    private var names: some View {
        ZStack {
            ForEach(spaces, id: \.id) { space in
                Text(verbatim: space.name)
                    .nimbraText(.subheadMedium)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded(.up) } action: { nameWidths[space.id] = $0 }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Picking

    private func tapped(_ space: NimbraCore.Space, at index: Int) {
        guard bar.isOpen else { return bar.open() }
        pick(index)
    }

    private func pick(_ index: Int) {
        let changes = index != bar.content.current
        bar.pick(index)
        guard changes, spaces.indices.contains(index) else { return }
        let id = spaces[index].id
        Task {
            await app.switchSpace(id)
            // It could not be shown: back to the one that is.
            bar.update(content(width: bar.content.width))
        }
    }

    /// Moving on the Spaces: from the button, opens them and picks the one under the finger;
    /// on the open row, scrolls it. A tap and a hold (the menu's) move less.
    private func drag(in geometry: TabBarGeometry) -> some Gesture {
        DragGesture(minimumDistance: SpaceDrag.threshold, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                let x = isRTL ? geometry.width - value.location.x : value.location.x
                bar.dragged(x: x - geometry.spaces(1).x, y: value.location.y)
            }
            .onEnded { value in
                switch bar.dragEnded(velocity: isRTL ? -value.velocity.width : value.velocity.width) {
                case .pick(let index): pick(index)
                case .add:
                    bar.endSlide()
                    editing = .new(shows: true)
                case .stay: bar.endSlide()
                case .cancel: bar.fold()
                case nil: break
                }
            }
    }
}

/// What the pill offers: a tab, or Compose, which opens the composer and is never open
/// itself.
nonisolated private enum TabBarItem: Hashable {
    case tab(AppTab)
    case compose

    static let allCases: [TabBarItem] = AppTab.allCases.map { .tab($0) } + [.compose]

    var title: Text {
        switch self {
        case .tab(let tab): Text(tab.title)
        case .compose: Text("Compose")
        }
    }

    var icon: NimbraIcon {
        switch self {
        case .tab(let tab): tab.icon
        case .compose: .compose
        }
    }
}

// MARK: - Motion

/// How far a piece of the bar has moved, in between while it springs.
private struct BarMotion {
    /// The bar: 0 closed, 1 open, a little past either on the way.
    var progress: CGFloat
    /// The piece's own place in the open bar.
    var x: CGFloat
    var width: CGFloat
    /// A Space with its name: 1.
    var emphasis: CGFloat
}

/// Draws `content` for every in-between of its values, as they animate: fades and places
/// follow the piece on screen instead of jumping to where the spring ends.
///
/// What a finger moves frame by frame without animation (the row's scroll) is not among
/// them: it would cut the springs short.
private struct BarMorph<Content: View>: View, Animatable {
    private var progress: CGFloat
    private var x: CGFloat
    private var width: CGFloat
    private var emphasis: CGFloat
    private let content: (BarMotion) -> Content

    init(
        progress: CGFloat, x: CGFloat = 0, width: CGFloat = 0, emphasis: CGFloat = 0,
        @ViewBuilder content: @escaping (BarMotion) -> Content
    ) {
        self.progress = progress
        self.x = x
        self.width = width
        self.emphasis = emphasis
        self.content = content
    }

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(AnimatablePair(progress, x), AnimatablePair(width, emphasis)) }
        set {
            progress = newValue.first.first
            x = newValue.first.second
            width = newValue.second.first
            emphasis = newValue.second.second
        }
    }

    var body: some View {
        content(BarMotion(progress: progress, x: x, width: width, emphasis: emphasis))
    }
}
