import NimbraCore
import SwiftUI

/// The phone's bar: Inbox, Mailboxes and Compose in one glass pill, and the round Space
/// button beside it, the glyph of the Space shown on its wash. A tap on the button folds
/// the tabs into the open one's icon while the Spaces come out of the button in a row;
/// pressing it and sliding picks one in a single movement; holding a Space in the row opens
/// its menu. The Space shown says which of its accounts is; tapped again, it has them all in a
/// panel over the row, in the same glass.
/// The button has the picture of the account shown, and has them all in a column that rises from it under
/// a finger that holds it or goes up: lifting picks one. (With one account, holding it opens
/// the Space's menu.) Without Spaces, Home stands for every account; with one account, the
/// tabs alone.
///
/// On the iPhone the pill has the folder button instead of the two tabs (`FolderTabs`), and its
/// folders rise over the bar (`FolderPanel`).
///
/// Both shapes stay where they are and change size, so the glass moves between them by
/// itself, in one container. Everything in them is placed by `TabBarGeometry` and
/// `SpaceRow`, measured from the side reading starts on: the views themselves are laid out
/// left to right, and each place is mirrored for a right-to-left language.
///
/// The button is on the right, or on the left if Settings › Appearance says so. The two
/// shapes then change places, and the tabs, the Spaces and their names keep the order they
/// are read in, + after the last Space.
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
    /// The folder button in place of the tabs.
    var folders: FolderActions?

    @Environment(AppModel.self) private var app
    @Environment(\.layoutDirection) private var direction
    @State private var editing: SpaceSheetMode?
    @State private var deleting: NimbraCore.Space?
    /// Each Space's name as wide as it is drawn, by Space id.
    @State private var nameWidths: [String: CGFloat] = [:]
    /// A finger is moving on the Spaces: false again also when the system takes it away.
    @GestureState private var isDragging = false
    /// Each account's name, by account id, and every account's ("").
    @State private var accountWidths: [String: CGFloat] = [:]
    /// The rows of a mixed list name their account in its colour: the column shows the same.
    @AppStorage(ListLook.accountNamesKey) private var accountNames = ListLook.accountNamesByDefault
    /// The account shown, as wide as it is under its Space's name.
    @State private var shownWidth: CGFloat = 0
    /// What the accounts' panel listed last.
    @State private var lastUnfolded = Unfolded()
    /// The room over the bar.
    @State private var above: CGFloat = 600
    /// The accounts were brought up once: the button no longer shows how.
    @AppStorage("Bar.Held") private var hasHeld = false
    /// How many times it showed how.
    @AppStorage("Bar.HoldHints") private var hints = 0
    @AppStorage(SpaceButtonSide.key) private var side = SpaceButtonSide.byDefault
    /// Once a run, and again after an account picked the longer way.
    @State private var canHint = true
    /// The Space VoiceOver is on, brought into view.
    @AccessibilityFocusState private var focused: String?

    private static let space = "PhoneTabBar"
    private static let glyphSize: CGFloat = 22
    /// Stronger than a chip's wash, which is over a plain background and not glass.
    private static let washOpacity = 0.36
    /// A tab's icon over its name, and alone in the folded circle.
    private static let tabIconSize: CGFloat = 22
    private static let foldedIconSize: CGFloat = 24
    /// How far the icon and its name sit from the pill's middle.
    private static let iconLift: CGFloat = 7.5
    private static let labelDrop: CGFloat = 12.5
    private static let mostHints = 3
    /// The arrows that say there are other accounts.
    private static let switchSize: CGFloat = 12
    /// The Space's colour in the glass, with its accounts up.
    private static let glassTint = 0.16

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
        .onGeometryChange(for: CGFloat.self) { proxy in
            // Under the status bar.
            max(0, proxy.frame(in: .global).minY - 64).rounded()
        } action: { if bar.isShown { above = $0 } }
        .overlay(alignment: isButtonOnLeft ? .bottomLeading : .bottomTrailing) { howTo }
        .overlay(alignment: isButtonOnLeft ? .bottomLeading : .bottomTrailing) {
            if bar.content.stops > 1 { column }
        }
        .overlay(alignment: .bottomLeading) {
            if let folders, bar.content.width > 0 {
                FolderPanel(bar: bar, geometry: bar.geometry, actions: folders, direction: direction, above: above)
            }
        }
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
        .onChange(of: bar.isChoosing) { _, isChoosing in
            if isChoosing { hasHeld = true }
        }
        .onChange(of: unfolded, initial: true) { _, unfolded in lastUnfolded = unfolded }
        .onChange(of: focused) { _, id in
            guard let id, let index = spaces.firstIndex(where: { $0.id == id }) else { return }
            bar.reveal(index)
        }
        // A Space made with +, or shown from elsewhere, is seen in the row first.
        .onChange(of: app.activeSpace) { bar.foldSoon(lingers: app.accountStops.count > 1) }
        .spaceEditing($editing, deleting: $deleting)
        .task(id: showsHowSoon) {
            guard showsHowSoon else { return }
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, bar.hint() else { return }
            canHint = false
            hints += 1
        }
    }

    /// The button has accounts to choose from, and nobody held it yet.
    private var showsHowSoon: Bool {
        canHint && !hasHeld && hints < Self.mostHints && bar.content.stops > 1 && bar.isShown && !bar.isOpen
            && !UIAccessibility.isVoiceOverRunning
    }

    private var spaces: [NimbraCore.Space] {
        guard showsSpaces else { return [] }
        return app.hasSpaces ? app.spaces : [home]
    }

    /// Before there are Spaces: every account's.
    private var home: NimbraCore.Space {
        NimbraCore.Space(id: app.activeSpace, name: String(localized: "Home"), icon: SpaceIcon.house.rawValue, color: nil, muted: false, hiddenFromBadge: false)
    }

    private var isRTL: Bool { direction == .rightToLeft }

    /// Everything mirrored by a right-to-left language, the button's side is too.
    private var isButtonOnLeft: Bool { isRTL != (side == .left) }

    private func content(width: CGFloat) -> PhoneTabBar.Content {
        let spaces = spaces
        return PhoneTabBar.Content(
            width: width,
            names: spaces.map { nameWidth(of: $0) },
            current: spaces.firstIndex { $0.id == app.activeSpace } ?? 0,
            stops: max(app.accountStops.count, 1),
            stop: app.accountStop,
            accountName: (accountWidths.values.max() ?? 0) + (accountNames ? AccountStripeDot.size + AccountColumn.gap : 0),
            above: above,
            side: side
        )
    }

    /// A Space's name, or the account shown under it when that is wider, but not much.
    private func nameWidth(of space: NimbraCore.Space) -> CGFloat {
        let name = nameWidths[space.id] ?? 0
        guard space.id == app.activeSpace, app.accountStops.count > 1 else { return name }
        return max(name, min(shownWidth + Self.switchSize + 3, 78))
    }

    /// `span` from the left of `container`.
    private func placed(_ span: BarSpan, in container: CGFloat) -> BarSpan {
        isRTL ? span.mirrored(in: container) : span
    }

    /// The same for the two shapes, which follow the button's side.
    private func sided(_ span: BarSpan, in container: CGFloat) -> BarSpan {
        isButtonOnLeft ? span.mirrored(in: container) : span
    }

    // MARK: The two shapes

    private func shapes(width: CGFloat) -> some View {
        let geometry = TabBarGeometry(width: width, hasSpaces: !spaces.isEmpty)
        // Close enough only when the spring brings them together.
        return GlassEffectContainer(spacing: TabBarGeometry.gap / 2) {
            BarMorph(progress: bar.isOpen ? 1 : 0, x: bar.storey) { motion in
                ZStack(alignment: .topLeading) {
                    if let folders {
                        FolderTabs(bar: bar, geometry: geometry, progress: motion.progress, actions: folders, direction: direction, isIconOnly: isIconOnly)
                    } else {
                        tabsShape(geometry, motion.progress)
                    }
                    if geometry.hasSpaces {
                        spacesShape(geometry, motion.progress, storey: max(0, motion.x))
                    }
                }
                .frame(width: width, height: TabBarGeometry.height, alignment: .topLeading)
            }
        }
        // Outside the container, which draws its glass over what is on it.
        .overlay(alignment: .topLeading) {
            if geometry.hasSpaces, othersUnread > 0 {
                unreadBadge
                    .frame(width: TabBarGeometry.height, height: TabBarGeometry.height, alignment: isButtonOnLeft ? .topLeading : .topTrailing)
                    .scaleEffect(bar.isLifted ? 1.14 : 1, anchor: .bottom)
                    .opacity(bar.isOpen || bar.isChoosing || bar.isBrowsing ? 0 : 1)
                    .offset(x: sided(geometry.spaces(0), in: width).x)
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
        .offset(x: sided(span, in: geometry.width).x)
    }

    private func tabButton(_ item: TabBarItem, isOpen: Bool, width: CGFloat, _ progress: CGFloat) -> some View {
        let labelled = isIconOnly ? 0 : TabBarGeometry.early(progress)
        // Folded, only the open tab is left, and brings the others back.
        let isFolded = bar.isOpen
        return Button {
            if bar.isOpen {
                bar.fold()
            } else {
                bar.lower()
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

    private func spacesShape(_ geometry: TabBarGeometry, _ progress: CGFloat, storey: CGFloat) -> some View {
        let span = geometry.spaces(progress)
        let late = TabBarGeometry.late(progress)
        let tint = spaces.indices.contains(bar.named) ? SpaceTint(spaces[bar.named].color).color : .clear
        let shape = RoundedRectangle(cornerRadius: TabBarGeometry.height / 2, style: .continuous)
        // What the Spaces scroll in: all of the button, then all but +.
        let list = placed(BarSpan(x: 0, width: max(0, span.width - SpaceRow.addWidth * TabBarGeometry.unit(progress))), in: span.width)
        return ZStack(alignment: .topLeading) {
            spaceList(width: list.width)
                .mask { edges(width: list.width, late: late) }
                .offset(x: list.x)
            // Slides with the last Space, as a name comes in.
            BarMorph(progress: bar.isOpen ? 1 : 0, x: bar.row.add) { motion in
                addButton
                    .opacity(TabBarGeometry.late(motion.progress))
                    .offset(x: placed(BarSpan(x: motion.x, width: SpaceRow.itemWidth), in: span.width).x)
            }
            buttonPicture
                .opacity(TabBarGeometry.early(progress))
                .offset(x: placed(BarSpan(x: 0, width: TabBarGeometry.height), in: span.width).x)
        }
        .frame(width: span.width, height: TabBarGeometry.height, alignment: .topLeading)
        .contentShape(.rect)
        // On the row alone: the panel over it scrolls by itself.
        .highPriorityGesture(drag(in: geometry))
        .simultaneousGesture(hold, isEnabled: !bar.isOpen && bar.content.stops > 1)
        .frame(width: span.width, height: TabBarGeometry.height + storey, alignment: .bottomLeading)
        .overlay(alignment: .bottom) {
            panel(width: geometry.spaces(1).width, storey: storey)
                .opacity(late)
                .padding(.bottom, TabBarGeometry.height)
        }
        .clipShape(shape)
        .contentShape(shape)
        // The column is there in its place.
        .animation(PhoneTabBar.panelFade(isUp: bar.isChoosing || bar.isBrowsing)) { $0.opacity(bar.isChoosing || bar.isBrowsing ? 0 : 1) }
        .contentShape(shape)
        .glassEffect(bar.isChoosing || bar.isBrowsing ? .identity : .regular.tint(tint.opacity(Self.glassTint * TabBarGeometry.unit(storey / 100))).interactive(), in: shape)
        .scaleEffect(bar.isLifted ? 1.14 : 1, anchor: .bottom)
        .accessibilityElement(children: .contain)
        .offset(x: sided(span, in: geometry.width).x, y: -storey)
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

    /// The wash behind the Space named, sliding along the row.
    private func wash(_ open: BarSpan, tint: SpaceTint, in width: CGFloat) -> some View {
        let scroll = bar.scroll.shown
        return BarMorph(progress: bar.isOpen ? 1 : 0, x: open.x, width: open.width) { motion in
            let place = placed(SpaceRow.wash(BarSpan(x: motion.x, width: motion.width), scroll: scroll, motion.progress), in: width)
            Capsule()
                .fill(tint.color.opacity(Self.washOpacity))
                // A circle around a glyph alone.
                .frame(width: place.width, height: min(place.width, TabBarGeometry.circle.width))
                .offset(x: place.x, y: (TabBarGeometry.height - min(place.width, TabBarGeometry.circle.width)) / 2)
                .opacity(TabBarGeometry.late(motion.progress))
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
        // Held, the closed button has its accounts.
        let hasMenu = app.hasSpaces && (isOpen || bar.content.stops < 2)
        return BarMorph(progress: isOpen ? 1 : 0, x: open.x, width: open.width, emphasis: isNamed && open.width > SpaceRow.itemWidth ? 1 : 0) { motion in
            let place = placed(SpaceRow.item(BarSpan(x: motion.x, width: motion.width), scroll: scroll, motion.progress), in: width)
            Button { tapped(space, at: index) } label: {
                spaceLabel(space, isNamed: isNamed, switches: isShown && bar.content.stops > 1, open: open.width, width: place.width, motion: motion, dot: unread == 0 ? .none : space.muted ? .muted : .unread)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(hasMenu)
            // The menu is held through a clear button: the system lifts what is held away from
            // the screen's bottom edge, and the glyph and name would leave the bar and their wash.
            .overlay {
                if hasMenu {
                    Button { tapped(space, at: index) } label: {
                        Color.clear.contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    // A line: the system draws a shadow around what it lifts.
                    .contentShape(.contextMenuPreview, MenuAnchor())
                    .contextMenu {
                        SpaceMenu(space: space, editing: $editing, deleting: $deleting)
                            .environment(\.layoutDirection, direction)
                    }
                }
            }
            .opacity(isShown ? 1 : TabBarGeometry.late(motion.progress))
            // Not one scrolled under + or out of the row.
            .allowsHitTesting(isOpen ? (0...width).contains(place.mid) : isShown)
            .accessibilityLabel(isOpen ? SpaceSwitcher.label(space, unread: unread) : buttonLabel(space))
            .accessibilityValue(isOpen ? (isShown && bar.content.stops > 1 ? shownName : Text(verbatim: "")) : bar.content.stops > 1 ? shownName : Text("Collapsed", comment: "The bar's Space button, closed: VoiceOver's state for a button that opens into a row of Spaces."))
            .modifier(StepsByVoiceOver(isOn: !isOpen && isShown && bar.content.stops > 1) { show(stop: bar.step(by: $0)) })
            .accessibilityAddTraits(isOpen && isShown ? .isSelected : [])
            .accessibilityHidden(!isOpen && !isShown)
            .accessibilityFocused($focused, equals: space.id)
            .offset(x: place.x)
        }
        .zIndex(isShown ? 1 : 0)
    }

    /// The glyph, from the middle of the button to its place before the name. `switches`: it is
    /// the Space shown and has several accounts; `open` is its width in the open row.
    private func spaceLabel(_ space: NimbraCore.Space, isNamed: Bool, switches: Bool, open: CGFloat, width: CGFloat, motion: BarMotion, dot: SpaceItem.Dot) -> some View {
        let opened = TabBarGeometry.unit(motion.progress)
        let late = TabBarGeometry.late(motion.progress)
        let named = TabBarGeometry.unit(motion.emphasis)
        let glyphMid = width / 2 + (SpaceRow.glyphMid - width / 2) * opened * named
        let slot = TabBarGeometry.height
        let glyph = placed(BarSpan(x: glyphMid - slot / 2, width: slot), in: width)
        let hasName = isNamed && open > SpaceRow.itemWidth
        let nameWidth = hasName ? open - SpaceRow.nameStart - SpaceRow.nameEnd : SpaceRow.nameWidth(nameWidths[space.id] ?? 0, view: bar.rowView)
        // Without room for its name, the arrows are under the glyph.
        let lifted = isNamed && !hasName && switches ? opened : 0
        let name = placed(BarSpan(x: SpaceRow.nameStart, width: nameWidth), in: width)
        return ZStack(alignment: .topLeading) {
            // The closed button is filled with the Space's colour: mail goes by under the glass,
            // and a glyph in that colour gets lost in it. Open, the colour is the wash's.
            let closed = isNamed ? 1 - opened : 0
            let tint = SpaceTint(space.color)
            SpaceGlyph(space, size: Self.glyphSize)
                .foregroundStyle(Color.textPrimary)
                .opacity(1 - closed)
                .overlay { SpaceGlyph(space, size: Self.glyphSize).foregroundStyle(tint.onFill).opacity(closed) }
                .background {
                    Circle()
                        .fill(tint.color)
                        .frame(width: TabBarGeometry.circle.width, height: TabBarGeometry.circle.width)
                        .opacity(closed)
                }
                .overlay(alignment: isRTL ? .topLeading : .topTrailing) {
                    if dot != .none {
                        SpaceUnreadDot(color: dot == .muted ? .textFaint : .accent, size: 7)
                            .offset(x: isRTL ? -5.5 : 5.5, y: -6.5)
                            .opacity(late * (1 - named))
                    }
                }
                .frame(width: slot, height: slot)
                // Closed, the picture of the account shown is in its place.
                .opacity(isNamed && pictured != nil ? late : 1)
                .offset(x: glyph.x, y: -5 * lifted)
            Icon(.updown, size: Self.switchSize)
                .foregroundStyle(Color.textPrimary)
                .frame(width: slot, height: slot)
                .offset(x: glyph.x, y: 14)
                .opacity(late * lifted)
            VStack(alignment: .leading, spacing: -1) {
                Text(verbatim: space.name)
                    .nimbraText(.subheadMedium)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                if switches {
                    HStack(spacing: 3) {
                        shownAccount
                            .nimbraText(.caption)
                            .lineLimit(1)
                        Icon(.updown, size: Self.switchSize)
                    }
                    .foregroundStyle(Color.textPrimary.opacity(0.8))
                }
            }
            .environment(\.layoutDirection, direction)
            .frame(width: nameWidth, height: TabBarGeometry.height, alignment: isRTL ? .trailing : .leading)
            .offset(x: name.x)
            .opacity(late * named)
        }
        .frame(width: width, height: TabBarGeometry.height, alignment: .topLeading)
        .contentShape(.capsule)
    }

    // MARK: Accounts

    /// What the panel lists.
    private struct Unfolded: Equatable {
        var stops: [String?] = []
        /// The one shown.
        var stop = 0
        var space: NimbraCore.Space?
    }

    /// Up, the accounts of the Space shown; on its way down, those it had: a Space picked in
    /// the row changes them at once.
    private var unfolded: Unfolded {
        guard bar.showsPanel else { return lastUnfolded }
        let current = bar.content.current
        return Unfolded(stops: app.accountStops, stop: bar.content.stop, space: spaces.indices.contains(current) ? spaces[current] : nil)
    }

    /// The accounts of the Space shown, over the row: each with its name, and all of them.
    ///
    /// There for as long as the glass is taller than the row, `storey` being how much, and not
    /// a view that comes and goes with a transition: going away, it would keep its place in the
    /// glass, whose top comes down, and slide over the Spaces.
    @ViewBuilder private func panel(width: CGFloat, storey: CGFloat) -> some View {
        if storey > 0.5 {
            let unfolded = unfolded
            let stops = unfolded.stops
            let height = AccountStorey.height(rows: stops.count, above: bar.content.above)
            let scrolls = AccountStorey.scrolls(rows: stops.count, above: bar.content.above)
            ScrollViewReader { reader in
                ScrollView {
                    // Not lazy: the one shown is scrolled to before it was ever drawn.
                    VStack(spacing: 0) {
                        ForEach(Array(stops.enumerated().reversed()), id: \.offset) { stop, id in
                            panelRow(stop, account: id.flatMap { app.account($0) }, in: unfolded)
                        }
                    }
                    .padding(.top, AccountStorey.inset)
                }
                .defaultScrollAnchor(.bottom)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .onAppear {
                    if unfolded.stop != 0 { reader.scrollTo(unfolded.stop, anchor: .center) }
                }
            }
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.black.opacity(scrolls ? 0 : 1), .black], startPoint: .top, endPoint: .bottom).frame(height: 20)
                    Rectangle()
                    LinearGradient(colors: [.black, .black.opacity(scrolls ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 5)
                }
            }
            .padding(.horizontal, AccountStorey.inset)
            .padding(.bottom, AccountStorey.gap)
            .frame(width: width, height: height)
            .environment(\.layoutDirection, direction)
            .opacity(TabBarGeometry.unit(storey / max(height, 1)))
            .allowsHitTesting(bar.showsPanel)
            .accessibilityHidden(!bar.showsPanel)
            .transition(.identity)
        }
    }

    private func panelRow(_ stop: Int, account: Account?, in unfolded: Unfolded) -> some View {
        let isPicked = unfolded.stop == stop
        let unread = account.map { app.inboxUnread($0.id) } ?? 0
        return Button {
            guard bar.takesTaps() else { return }
            bar.pickStop(stop)
            canHint = true
            show(stop: stop)
        } label: {
            HStack(spacing: 12) {
                if let account {
                    AccountAvatar(account: account, size: AccountStorey.picture, isNamed: true)
                } else if let space = unfolded.space {
                    let tint = SpaceTint(space.color)
                    SpaceGlyph(space, size: 18)
                        .foregroundStyle(tint.onFill)
                        .frame(width: AccountStorey.picture, height: AccountStorey.picture)
                        .background(tint.color, in: .circle)
                }
                Group {
                    if let account { Text(verbatim: app.distinctName(account)) } else { Text("All accounts") }
                }
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                if unread > 0 {
                    Text(unread, format: .number)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .padding(.leading, (AccountStorey.rowHeight - AccountStorey.picture) / 2)
            .padding(.trailing, 14)
            .frame(height: AccountStorey.rowHeight)
            .background { if isPicked { Capsule().fill(Color.textPrimary.opacity(0.12)) } }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    /// Under the name of the Space shown: the account shown, or all of them.
    private var shownAccount: Text {
        let stops = app.accountStops
        let stop = bar.content.stop
        guard stops.indices.contains(stop), let id = stops[stop], let account = app.account(id) else { return Text("All") }
        return Text(verbatim: app.distinctName(account))
    }

    /// The account the closed button shows; nil when it is every one, or the only one.
    private var pictured: Account? {
        let stops = app.accountStops
        let stop = bar.content.stop
        guard stops.count > 1, stops.indices.contains(stop) else { return nil }
        return stops[stop].flatMap { app.account($0) }
    }

    /// Its picture on the closed button, in place of the Space's glyph.
    @ViewBuilder private var buttonPicture: some View {
        if let pictured {
            AccountAvatar(account: pictured, size: 40, isNamed: true)
                .frame(width: TabBarGeometry.height, height: TabBarGeometry.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The accounts over the round button, growing out of it.
    private var column: some View {
        let column = bar.column
        let isUp = bar.isChoosing
        let corner: Alignment = isButtonOnLeft ? .bottomLeading : .bottomTrailing
        return VStack(spacing: 0) {
            ForEach(Array(app.accountStops.enumerated().reversed()), id: \.offset) { stop, id in
                columnRow(stop, account: id.flatMap { app.account($0) }, in: column)
            }
        }
        .padding(AccountColumn.inset)
        .frame(width: column.width, height: column.height, alignment: corner)
        .frame(width: isUp ? column.width : TabBarGeometry.height, height: isUp ? column.height : TabBarGeometry.height, alignment: corner)
        .clipShape(.rect(cornerRadius: TabBarGeometry.height / 2))
        .contentShape(.rect(cornerRadius: TabBarGeometry.height / 2))
        .glassEffect(.regular, in: .rect(cornerRadius: TabBarGeometry.height / 2))
        .animation(PhoneTabBar.panelFade(isUp: isUp)) { $0.opacity(isUp ? 1 : 0) }
        .allowsHitTesting(isUp)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!isUp)
    }

    private func columnRow(_ stop: Int, account: Account?, in column: AccountColumn) -> some View {
        let tint = SpaceTint(app.shownSpace?.color)
        let isMarked = bar.marked == stop
        return Button { choose(stop) } label: {
            HStack(spacing: AccountColumn.gap) {
                let name = Group {
                    if let account { Text(verbatim: app.distinctName(account)) } else { Text("All accounts") }
                }
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .environment(\.layoutDirection, direction)
                .frame(maxWidth: .infinity, alignment: isButtonOnLeft ? .leading : .trailing)
                let picture = Group {
                    if let account {
                        AccountAvatar(account: account, size: column.picture, isNamed: true)
                    } else if spaces.indices.contains(bar.content.current) {
                        SpaceGlyph(spaces[bar.content.current], size: Self.glyphSize)
                            .foregroundStyle(tint.onFill)
                            .frame(width: column.picture, height: column.picture)
                            .background(tint.color, in: .circle)
                    }
                }
                .frame(width: column.picture, height: column.picture)
                let dot = Group {
                    if accountNames, let account { AccountStripeDot(id: account.id) }
                }
                if isButtonOnLeft { picture; dot; name } else { name; dot; picture }
            }
            // The pictures' middle is the button's.
            .padding(isButtonOnLeft ? .leading : .trailing, TabBarGeometry.height / 2 - AccountColumn.inset - column.picture / 2)
            .padding(isButtonOnLeft ? .trailing : .leading, AccountColumn.lead - AccountColumn.inset)
            .frame(height: column.rowHeight)
            .background {
                if isMarked { Capsule().fill(tint.wash) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(bar.content.stop == stop ? .isSelected : [])
    }

    private func choose(_ stop: Int) {
        bar.choose(stop)
        // The one shown too: it leaves the list of accounts to sign in to (`showAccount`).
        show(stop: stop)
    }

    /// The account shown, or every one.
    private var shownName: Text {
        let stops = app.accountStops
        let stop = bar.content.stop
        guard stops.indices.contains(stop), let id = stops[stop], let account = app.account(id) else { return Text("All accounts") }
        return Text(verbatim: app.distinctName(account))
    }

    /// How to choose an account, over the button the first times it shows with several.
    @ViewBuilder private var howTo: some View {
        if bar.isHinting {
            Text("Touch and hold to choose an account", comment: "Over the bar's round button, the first times it shows with several accounts: holding it brings them up.")
                .nimbraText(.subheadMedium)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(OverTheButton(direction: direction, isOnLeft: isButtonOnLeft))
        }
    }

    private func show(stop: Int) {
        let stops = app.accountStops
        guard stops.indices.contains(stop) else { return }
        app.showAccount(stops[stop])
    }

    private var addButton: some View {
        Button {
            guard bar.takesTaps() else { return }
            editing = .new(shows: true)
        } label: {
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
        // On the button's rim.
        SpaceUnreadDot(color: .accent, size: 10)
            .offset(x: isButtonOnLeft ? 4 : -4, y: 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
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
            if app.accountStops.count > 1 {
                shownAccount
                    .nimbraText(.caption)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded(.up) } action: { shownWidth = $0 }
                ForEach(app.accountStops, id: \.self) { id in
                    Group {
                        if let account = id.flatMap({ app.account($0) }) { Text(verbatim: app.distinctName(account)) } else { Text("All accounts") }
                    }
                    .nimbraText(.subheadMedium)
                    .lineLimit(1)
                    .fixedSize()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded(.up) } action: { accountWidths[id ?? ""] = $0 }
                    .onDisappear { accountWidths[id ?? ""] = nil }
                }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Picking

    private func tapped(_ space: NimbraCore.Space, at index: Int) {
        // The finger that held it lifts: the accounts stay up, to be tapped.
        guard !bar.isChoosing else { return }
        guard bar.isOpen else { return bar.open() }
        guard bar.takesTaps() else { return }
        // The Space shown: its accounts, up or down again.
        if index == bar.content.current, bar.content.stops > 1 {
            return bar.unfold()
        }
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

    /// Holding the button brings its accounts up, under the finger or, once it lifts, to tap.
    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.22, maximumDistance: SpaceDrag.threshold)
            .onEnded { _ in bar.rise() }
    }

    /// Moving on the Spaces: from the button, opens them and picks the one under the finger;
    /// on the open row, scrolls it; up from the button, picks an account. A tap and a hold (the menu's) move less.
    private func drag(in geometry: TabBarGeometry) -> some Gesture {
        DragGesture(minimumDistance: SpaceDrag.threshold, coordinateSpace: .named(Self.space))
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                let shape = sided(geometry.spaces(1), in: geometry.width)
                let inShape = value.location.x - shape.x
                let read = isRTL ? shape.width - inShape : inShape
                let upright = abs(value.translation.height) > abs(value.translation.width)
                bar.dragged(x: read, y: value.location.y, upright: upright)
            }
            .onEnded { value in
                switch bar.dragEnded(velocity: isRTL ? -value.velocity.width : value.velocity.width) {
                case .pick(let index): pick(index)
                case .add:
                    bar.endSlide()
                    editing = .new(shows: true)
                case .stay: bar.endSlide()
                case .cancel: bar.fold()
                case .stop(let stop): choose(stop)
                case nil: break
                }
            }
    }
}

/// Where a Space's menu comes out: along its top edge.
nonisolated private struct MenuAnchor: Shape {
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1))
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

/// Words on glass over the round button, for a moment.
private struct OverTheButton: ViewModifier {
    let direction: LayoutDirection
    let isOnLeft: Bool

    func body(content: Content) -> some View {
        content
            .environment(\.layoutDirection, direction)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
            .frame(maxWidth: 300, alignment: isOnLeft ? .leading : .trailing)
            .padding(.bottom, TabBarGeometry.height + 10)
            .fixedSize(horizontal: false, vertical: true)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .transition(.opacity)
    }
}

/// The round button's accounts by VoiceOver: a swipe up or down on it.
private struct StepsByVoiceOver: ViewModifier {
    let isOn: Bool
    let step: (Int) -> Void

    func body(content: Content) -> some View {
        if isOn {
            content.accessibilityAdjustableAction { step($0 == .increment ? 1 : -1) }
        } else {
            content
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
