import NimbraCore
import SwiftUI

/// 18 · Spaces · Mailboxes: the Spaces' row where it is always open, at the bottom of the
/// sidebar and of Mailboxes on an iPhone Duo's open screen. It looks and works as the open row
/// in the phone's bar (`PhoneTabBarView`): the Space shown with its name on its colour, the
/// others by their glyph, + fixed at the end. A tap shows a Space, touch and hold opens its
/// menu (`SpaceMenu`). A drag along it scrolls when there are more than fit, by finger or
/// trackpad, and otherwise picks the Space it ends on. Without Spaces: Home, standing for
/// every account, and +, which makes the first one.
struct SpaceSwitcher: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var editing: SpaceSheetMode?
    @State private var deleting: NimbraCore.Space?
    /// Tapped, and highlighted until it is shown.
    @State private var picked: String?
    /// What a finger sliding along the row is on.
    @State private var slid: SwitcherTarget?
    @GestureState private var isSliding = false
    @State private var ends = RowEnds()
    /// Where each Space and + are, while they all fit.
    @State private var places: [String: CGRect] = [:]
    @State private var addPlace = CGRect.zero
    @Namespace private var row

    /// The band's height, the phone's bar's.
    static let height = TabBarGeometry.height
    private static let space = "SpaceSwitcher"

    /// The Space with its name and wash.
    private var named: String {
        if case .space(let id) = slid { id } else { picked ?? app.activeSpace }
    }

    var body: some View {
        HStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: SpaceRow.itemGap) {
                        if app.hasSpaces {
                            ForEach(app.spaces, id: \.id) { space in
                                item(space).id(space.id)
                            }
                        } else {
                            home
                        }
                    }
                    .padding(.horizontal, SpaceRow.inset)
                    .frame(height: Self.height)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .onScrollGeometryChange(for: RowEnds.self) { RowEnds($0) } action: { _, now in ends = now }
                .mask { fade }
                .onChange(of: app.activeSpace, initial: true) { before, shown in
                    picked = nil
                    guard !shown.isEmpty else { return }
                    withAnimation(before == shown ? nil : animation) { proxy.scrollTo(shown, anchor: .center) }
                }
            }
            add
        }
        .frame(height: Self.height)
        .clipShape(.capsule)
        .contentShape(.capsule)
        .coordinateSpace(.named(Self.space))
        .highPriorityGesture(slide, including: app.hasSpaces && slides ? .all : .subviews)
        .glassEffect(.regular, in: .capsule)
        .animation(animation, value: named)
        // The band keeps its height, so what is in it grows only so far.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .sensoryFeedback(.selection, trigger: named)
        .onChange(of: isSliding) { _, sliding in
            // The system took the finger: nothing is picked.
            if !sliding { slid = nil }
        }
        .accessibilityElement(children: .contain)
        .spaceEditing($editing, deleting: $deleting)
    }

    /// Whether a drag slides along the row rather than scrolling it. A long name under the
    /// finger can take the row past its room: the slide goes on.
    private var slides: Bool { slid != nil || !ends.overflows }

    private var animation: Animation? { reduceMotion ? nil : .smooth(duration: 0.25) }

    // MARK: Items

    private func item(_ space: NimbraCore.Space) -> some View {
        let unread = app.spaceUnread(space)
        return Button { pick(space.id) } label: {
            SpaceItem(space, isShown: space.id == named, dot: unread == 0 ? .none : space.muted ? .muted : .unread, row: row)
        }
        .buttonStyle(.plain)
        .contentShape(.contextMenuPreview, .capsule)
        .contextMenu {
            SpaceMenu(space: space, editing: $editing, deleting: $deleting)
        }
        .onGeometryChange(for: CGRect?.self) { [slides] proxy in
            // Not followed while the row scrolls: only a row that fits is slid along.
            slides ? proxy.frame(in: .named(Self.space)) : nil
        } action: { places[space.id] = $0 }
        .accessibilityLabel(Self.label(space, unread: unread))
        .accessibilityAddTraits(space.id == app.activeSpace ? .isSelected : [])
    }

    private var add: some View {
        Button { editing = .new(shows: true) } label: {
            Icon(.plus, size: SpaceItem.glyphSize)
                .foregroundStyle(slid == .add ? Color.textPrimary : Color.textSecondary)
                .frame(width: SpaceRow.itemWidth, height: Self.height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.trailing, SpaceRow.inset)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { addPlace = $0 }
        .accessibilityLabel(Text("New Space", comment: "Spaces: the switcher's + button, and the title of its sheet."))
    }

    /// Before there are Spaces: Home, on a violet wash. It has no menu.
    private var home: some View {
        SpaceItem(icon: SpaceIcon.house.rawValue, name: "", tint: SpaceTint(nil), isShown: true)
            .accessibilityElement()
            .accessibilityLabel(Text("Home, all accounts", comment: "Spaces: what VoiceOver says of the switcher's one item before there are Spaces."))
            .accessibilityAddTraits(.isSelected)
    }

    /// The row fades at an end with more Spaces behind it.
    private var fade: some View {
        HStack(spacing: 0) {
            LinearGradient(colors: [.black.opacity(ends.before ? 0 : 1), .black], startPoint: .leading, endPoint: .trailing)
                .frame(width: SpaceRow.edgeFade)
            Color.black
            LinearGradient(colors: [.black, .black.opacity(ends.after ? 0 : 1)], startPoint: .leading, endPoint: .trailing)
                .frame(width: SpaceRow.edgeFade)
        }
        // The scroll counts from the left in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    // MARK: Picking

    private func pick(_ id: String) {
        guard id != app.activeSpace else { return }
        picked = id
        Task {
            await app.switchSpace(id)
            // It could not be shown: back to the one that is.
            if picked == id { picked = nil }
        }
    }

    /// Along a row that fits, the Space under the finger is highlighted, and picked as it lifts.
    private var slide: some Gesture {
        DragGesture(minimumDistance: SpaceDrag.threshold, coordinateSpace: .named(Self.space))
            .updating($isSliding) { _, sliding, _ in sliding = true }
            .onChanged { slid = target(at: $0.location) }
            .onEnded { drag in
                let end = target(at: drag.location)
                slid = nil
                switch end {
                case .space(let id): pick(id)
                case .add: editing = .new(shows: true)
                case nil: break
                }
            }
    }

    private func target(at point: CGPoint) -> SwitcherTarget? {
        let ids = Set(app.spaces.map(\.id))
        return SwitcherTarget.at(point, spaces: places.filter { ids.contains($0.key) }, add: addPlace)
    }

    /// What VoiceOver says of a Space's item: its name, and its unread (muted).
    static func label(_ space: NimbraCore.Space, unread: Int) -> Text {
        guard unread > 0 else { return Text(verbatim: space.name) }
        return space.muted
            ? Text("\(space.name), \(unread) unread, muted", comment: "Spaces: VoiceOver on a muted Space in the switcher with unread mail (its dot is grey).")
            : Text("\(space.name), \(unread) unread", comment: "Spaces: VoiceOver on a Space in the switcher with unread mail.")
    }
}

/// What a finger sliding along the switcher is on.
nonisolated enum SwitcherTarget: Equatable, Sendable {
    case space(String)
    case add

    /// The Space nearest `point`, or + on it and past it, on whichever side it is; nil well
    /// above the band, whose top is at 0.
    static func at(_ point: CGPoint, spaces: [String: CGRect], add: CGRect) -> SwitcherTarget? {
        guard point.y >= -SpaceRow.cancelDistance,
              let nearest = spaces.min(by: { abs($0.value.midX - point.x) < abs($1.value.midX - point.x) })
        else { return nil }
        let isOnAdd = add.midX > nearest.value.midX ? point.x >= add.minX : point.x <= add.maxX
        return isOnAdd ? .add : .space(nearest.key)
    }
}

/// Whether the row has more Spaces than fit, and at which ends they are.
nonisolated private struct RowEnds: Equatable, Sendable {
    var overflows = false
    var before = false
    var after = false

    init() {}

    init(_ scroll: ScrollGeometry) {
        let rest = scroll.contentSize.width - scroll.containerSize.width
        overflows = rest > 0.5
        before = overflows && scroll.contentOffset.x > 3
        after = overflows && scroll.contentOffset.x < rest - 3
    }
}

/// A Space's menu (18 · Spaces · Space menu): Rename…, its icon, its colour (the swatches
/// inline), Mute or Unmute notifications, Hide from or Show on badge, and Delete Space….
struct SpaceMenu: View {
    let space: NimbraCore.Space
    @Binding var editing: SpaceSheetMode?
    @Binding var deleting: NimbraCore.Space?
    @Environment(AppModel.self) private var app

    var body: some View {
        Button { editing = .edit(space) } label: {
            Label { Text("Rename…", comment: "Spaces: a Space's menu, opens Edit Space.") } icon: { Icon(.pencil) }
        }
        Menu {
            Picker(selection: icon) {
                Text("Letter", comment: "Spaces: the icon choice that shows the first letter of the Space's name.")
                    .tag(String?.none)
                ForEach(SpaceIcon.allCases) { choice in
                    Label { choice.title } icon: { Icon(choice.glyph) }
                        .tag(String?.some(choice.rawValue))
                }
            } label: {
                Text("Icon", comment: "Spaces: a Space's icon, in its menu and its sheet.")
            }
            .pickerStyle(.inline)
        } label: {
            Text("Icon", comment: "Spaces: a Space's icon, in its menu and its sheet.")
        }
        Picker(selection: color) {
            Image(uiImage: SwatchImage.make(nil))
                .accessibilityLabel(Text("No color", comment: "Spaces: the colour choice for none (the accent)."))
                .tag(String?.none)
            ForEach(app.palette, id: \.hex) { swatch in
                Image(uiImage: SwatchImage.make(swatch.hex))
                    .accessibilityLabel(swatch.label)
                    .tag(String?.some(swatch.hex))
            }
        } label: {
            Text("Color", comment: "Spaces: a Space's colour, in its menu and its sheet.")
        }
        .pickerStyle(.palette)
        Button {
            Task { await app.muteSpace(space.id, muted: !space.muted) }
        } label: {
            Label {
                space.muted
                    ? Text("Unmute notifications", comment: "Spaces: a muted Space's menu.")
                    : Text("Mute notifications", comment: "Spaces: a Space's menu: its accounts' new mail stops notifying.")
            } icon: {
                Icon(space.muted ? .bell : .bellOff)
            }
        }
        Button {
            Task { await app.hideSpaceFromBadge(space.id, hidden: !space.hiddenFromBadge) }
        } label: {
            Label {
                space.hiddenFromBadge
                    ? Text("Show on badge", comment: "Spaces: a Space's menu: the app icon's badge counts its unread mail again.")
                    : Text("Hide from badge", comment: "Spaces: a Space's menu: the app icon's badge leaves its unread mail out.")
            } icon: {
                Icon(space.hiddenFromBadge ? .mailDot : .eyeOff)
            }
        }
        Button(role: .destructive) { deleting = space } label: {
            Label { Text("Delete Space…", comment: "Spaces: a Space's menu, asks first.") } icon: { Icon(.trash) }
        }
    }

    private var icon: Binding<String?> {
        Binding {
            SpaceIcon(space.icon)?.rawValue
        } set: { picked in
            let space = space
            Task { await app.updateSpace(space.id, name: "", icon: picked, color: space.color) }
        }
    }

    private var color: Binding<String?> {
        Binding {
            space.color?.lowercased()
        } set: { picked in
            let space = space
            Task { await app.updateSpace(space.id, name: "", icon: space.icon, color: picked) }
        }
    }
}

/// A colour swatch for a menu's palette (menus draw images, not views): a dot in the
/// colour, or a dashed ring for none, 20 pt as in the Figma menu.
enum SwatchImage {
    private static var made: [String: UIImage] = [:]

    /// The colours' dots are kept; the ring for none is drawn each time, in the text colour of
    /// the side (Light or Dark) shown now.
    static func make(_ hex: String?) -> UIImage {
        let key = hex ?? "none"
        if hex != nil, let image = made[key] { return image }
        let side: CGFloat = 20
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { _ in
            if let color = UIColor(engineHex: hex) {
                color.setFill()
                UIBezierPath(ovalIn: CGRect(x: 3, y: 3, width: side - 6, height: side - 6)).fill()
            } else {
                let ring = UIBezierPath(ovalIn: CGRect(x: 3.75, y: 3.75, width: side - 7.5, height: side - 7.5))
                ring.lineWidth = 1.5
                ring.setLineDash([2, 2], count: 2, phase: 0)
                UIColor.textTertiary.setStroke()
                ring.stroke()
            }
        }.withRenderingMode(.alwaysOriginal)
        if hex != nil { made[key] = image }
        return image
    }
}

// MARK: - The sheet and the delete confirm

/// New Space (from + or Settings) or Edit Space (Rename…, Edit in Settings).
enum SpaceSheetMode: Identifiable {
    /// `shows`: the new Space is shown once made (the switcher's +), not from Settings.
    case new(shows: Bool)
    case edit(NimbraCore.Space)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let space): space.id
        }
    }
}

/// New or Edit Space's sheet while `editing` is set, and Delete Space's confirm while
/// `deleting` is (18 · Spaces · Delete).
struct SpaceEditing: ViewModifier {
    @Binding var editing: SpaceSheetMode?
    @Binding var deleting: NimbraCore.Space?
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content
            .sheet(item: $editing) { SpaceSheet(mode: $0) }
            .alert(title, isPresented: isDeleting, presenting: deleting) { space in
                Button(role: .cancel) {} label: { Text("Cancel") }
                Button(role: .destructive) {
                    Task { await app.removeSpace(space.id) }
                } label: {
                    Text("Delete Space", comment: "Spaces: confirms deleting a Space.")
                }
            } message: { space in
                Text("Its accounts move to \(firstLeft(after: space)). No mail is deleted.", comment: "Spaces: Delete Space's confirm. The Space named is the one its accounts move to.")
            }
    }

    private var isDeleting: Binding<Bool> {
        Binding { deleting != nil } set: { if !$0 { deleting = nil } }
    }

    private var title: Text {
        deleting.map { Text("Delete “\($0.name)”?") } ?? Text(verbatim: "")
    }

    /// Where a deleted Space's accounts go: the first one left, or Home (every account) after
    /// the last.
    private func firstLeft(after space: NimbraCore.Space) -> String {
        app.spaces.first { $0.id != space.id }?.name ?? String(localized: "Home", comment: "Spaces: the switcher's item standing for every account while there are no Spaces.")
    }
}

extension View {
    func spaceEditing(_ editing: Binding<SpaceSheetMode?>, deleting: Binding<NimbraCore.Space?>) -> some View {
        modifier(SpaceEditing(editing: editing, deleting: deleting))
    }
}
