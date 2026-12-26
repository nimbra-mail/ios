import NimbraCore
import SwiftUI

/// 18 · Spaces · Mailboxes: the glass band at the bottom of the sidebar, and of Mailboxes on
/// an iPhone Duo's open screen (the phone's Spaces are in its bar, `PhoneTabBarView`), one
/// Space Item per Space and + at the right end. It scrolls sideways when they don't fit,
/// keeping the Space shown in view. A tap shows a Space, touch and hold opens its menu
/// (`SpaceMenu`). Without Spaces: Home, standing for every account, and +, which makes the
/// first one.
struct SpaceSwitcher: View {
    @Environment(AppModel.self) private var app
    @State private var editing: SpaceSheetMode?
    @State private var deleting: NimbraCore.Space?

    /// The band's height (Figma: 44).
    static let height: CGFloat = 44

    var body: some View {
        HStack(spacing: 6) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        if app.hasSpaces {
                            ForEach(app.spaces, id: \.id) { space in
                                item(space).id(space.id)
                            }
                        } else {
                            home
                        }
                    }
                    // Room for an unread dot over an item's corner.
                    .padding(.vertical, 4)
                }
                .scrollIndicators(.hidden)
                .onChange(of: app.activeSpace, initial: true) { _, shown in
                    guard !shown.isEmpty else { return }
                    withAnimation(.smooth) { proxy.scrollTo(shown, anchor: .center) }
                }
            }
            Button { editing = .new(shows: true) } label: {
                Icon(.plus, size: 18)
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 28, height: 28)
                    .contentShape(.rect(cornerRadius: 9))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("New Space", comment: "Spaces: the switcher's + button, and the title of its sheet."))
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .glassEffect(.regular, in: .capsule)
        .accessibilityElement(children: .contain)
        .spaceEditing($editing, deleting: $deleting)
    }

    // MARK: Items

    private func item(_ space: NimbraCore.Space) -> some View {
        let shown = space.id == app.activeSpace
        let unread = app.spaceUnread(space)
        return Button {
            Task { await app.switchSpace(space.id) }
        } label: {
            SpaceItem(space, isShown: shown, dot: unread == 0 ? .none : space.muted ? .muted : .unread)
        }
        .buttonStyle(.plain)
        .contextMenu {
            SpaceMenu(space: space, editing: $editing, deleting: $deleting)
        }
        .accessibilityLabel(Self.label(space, unread: unread))
        .accessibilityAddTraits(shown ? .isSelected : [])
    }

    /// Before there are Spaces: Home, on a violet wash. It has no menu.
    private var home: some View {
        SpaceChip(icon: SpaceIcon.house.rawValue, name: "", tint: SpaceTint(nil), side: 28, glyph: 16)
            .accessibilityElement()
            .accessibilityLabel(Text("Home, all accounts", comment: "Spaces: what VoiceOver says of the switcher's one item before there are Spaces."))
            .accessibilityAddTraits(.isSelected)
    }

    /// What VoiceOver says of a Space's item: its name, and its unread (muted).
    static func label(_ space: NimbraCore.Space, unread: Int) -> Text {
        guard unread > 0 else { return Text(verbatim: space.name) }
        return space.muted
            ? Text("\(space.name), \(unread) unread, muted", comment: "Spaces: VoiceOver on a muted Space in the switcher with unread mail (its dot is grey).")
            : Text("\(space.name), \(unread) unread", comment: "Spaces: VoiceOver on a Space in the switcher with unread mail.")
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

    /// The Space a deleted one's accounts go to: the first one left.
    private func firstLeft(after space: NimbraCore.Space) -> String {
        app.spaces.first { $0.id != space.id }?.name ?? ""
    }
}

extension View {
    func spaceEditing(_ editing: Binding<SpaceSheetMode?>, deleting: Binding<NimbraCore.Space?>) -> some View {
        modifier(SpaceEditing(editing: editing, deleting: deleting))
    }
}
