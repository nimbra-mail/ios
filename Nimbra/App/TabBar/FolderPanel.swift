import NimbraCore
import SwiftUI

/// The folders, growing out of the bar's folder button: the inbox where the button was, right
/// under the thumb, the other mailboxes above it, then the labels of the account shown, which
/// scroll when there are many.
struct FolderPanel: View {
    let bar: PhoneTabBar
    let geometry: TabBarGeometry
    let actions: FolderActions
    let direction: LayoutDirection
    /// The room over the bar.
    let above: CGFloat

    @Environment(AppModel.self) private var app
    @State private var labelEdit: LabelEdit?
    @State private var height: CGFloat = 0
    @State private var labelsHeight: CGFloat = 0

    private static let inset: CGFloat = 8
    private static let rowHeight: CGFloat = 47
    private static let mostLabels: CGFloat = 176
    private static let widest: CGFloat = 420
    private static let corner: CGFloat = 34

    var body: some View {
        let isUp = bar.isBrowsing
        let width = min(geometry.width, Self.widest)
        let closed = geometry.tabs(0).width
        let side: Alignment = !geometry.hasSpaces ? .bottom : direction == .rightToLeft ? .bottomTrailing : .bottomLeading
        let shape = RoundedRectangle(cornerRadius: isUp ? Self.corner : TabBarGeometry.height / 2, style: .continuous)
        content
            .frame(width: width)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(width: isUp ? width : closed, height: isUp ? max(height, TabBarGeometry.height) : TabBarGeometry.height, alignment: side)
            .clipShape(shape)
            .contentShape(shape)
            .glassEffect(.regular, in: shape)
            .animation(PhoneTabBar.panelFade(isUp: isUp)) { $0.opacity(isUp ? 1 : 0) }
            .allowsHitTesting(isUp)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(isUp ? .isModal : [])
            .accessibilityHidden(!isUp)
            .frame(width: geometry.width, alignment: side)
            .labelEditing($labelEdit)
            // Their labels and counts, up to date.
            .task(id: isUp) {
                guard isUp else { return }
                for account in app.barLabelsAccount.map({ [$0] }) ?? app.spaceAccounts {
                    await app.showMailboxes(account.id)
                }
            }
    }

    private var content: some View {
        VStack(spacing: 0) {
            labels
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 2), GridItem(.flexible(), spacing: 2)], spacing: 2) {
                ForEach(app.barFolders) { row($0) }
            }
            .padding(.bottom, 2)
            row(BarFolder(list: .inbox, icon: .inbox, name: app.folderName(.inbox), count: app.unreadCount(nil)), height: TabBarGeometry.height - Self.inset)
        }
        .padding(Self.inset)
        .environment(\.layoutDirection, direction)
    }

    private func row(_ folder: BarFolder, height: CGFloat = rowHeight) -> some View {
        let isCurrent = folder.list == actions.current
        return Button { pick(folder.list) } label: {
            HStack(spacing: 10) {
                Icon(folder.icon)
                Text(verbatim: folder.name)
                    .nimbraText(isCurrent ? .subheadMedium : .subhead)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if folder.count > 0 {
                    Text(folder.count, format: .number)
                        .nimbraText(.footnote)
                        .foregroundStyle(Color.textSecondary)
                }
            }
            .foregroundStyle(isCurrent ? Color.accent : Color.textPrimary)
            .padding(.leading, 13)
            .padding(.trailing, 10)
            .frame(maxWidth: .infinity, minHeight: height)
            .background { wash(folder.list) }
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .modifier(FolderSpot(bar: bar, list: folder.list))
    }

    /// Behind the place open, and the one under the finger.
    @ViewBuilder
    private func wash(_ list: ListChoice) -> some View {
        if bar.markedFolder.map({ $0 == list }) ?? (list == actions.current) {
            Capsule().fill(Color.surfaceSelected)
        }
    }

    // MARK: Labels

    @ViewBuilder
    private var labels: some View {
        if let account = app.barLabelsAccount {
            let room = above + TabBarGeometry.height - (height - min(labelsHeight, height)) - 12
            ScrollView {
                FlowLayout(spacing: 6, lineSpacing: 6) {
                    ForEach(LabelTree.nodes(app.labels(account.id))) { chip($0, in: account) }
                    ForEach(app.sharedMailboxes(account.id).flatMap(\.places)) { folder in
                        label(Text(verbatim: "\(folder.mailbox) / \(folder.title)"), tint: .textTertiary, list: .listing(ListingKey(account: account.id, mailbox: .label(id: folder.id))))
                    }
                    ForEach(app.sharedMailboxes(account.id).flatMap(\.folders)) { chip($0, in: account, isShared: true) }
                    newLabel(in: account)
                }
                .padding(.horizontal, 4)
                .padding(.top, 6)
                .padding(.bottom, 10)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { labelsHeight = $0 }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            // More of them under the mailboxes: they fade out rather than stop short.
            .mask {
                VStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 12)
                }
            }
            .frame(height: min(labelsHeight, Self.mostLabels, max(room, 56)))
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bar.labelsFrame = $0 }
        } else if app.spaceAccounts.count > 1 {
            Text("Choose one account to see its labels and folders.", comment: "The bar's folders, with every account shown together: labels and folders are listed for one account only.")
                .nimbraText(.footnote)
                .foregroundStyle(Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 13)
                .padding(.top, 10)
                .padding(.bottom, 8)
        }
    }

    private func chip(_ node: LabelTree.Node, in account: Account, isShared: Bool = false) -> some View {
        label(Text(verbatim: node.label.name.replacing("/", with: " / ")), tint: node.tint, list: .listing(ListingKey(account: account.id, mailbox: .label(id: node.id))))
            .contentShape(.contextMenuPreview, .capsule)
            .contextMenu {
                if !isShared { LabelMenu(label: node.label, account: account, edit: edit) }
            }
    }

    private func label(_ name: Text, tint: Color, list: ListChoice) -> some View {
        let isCurrent = list == actions.current
        return Button { pick(list) } label: {
            HStack(spacing: 8) {
                Circle().fill(tint).frame(width: 9, height: 9)
                name
                    .nimbraText(isCurrent ? .subheadMedium : .subhead)
                    .foregroundStyle(isCurrent ? Color.accent : Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .modifier(FolderChip(isMarked: bar.markedFolder.map { $0 == list } ?? isCurrent))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .modifier(FolderSpot(bar: bar, list: list, isLabel: true))
    }

    private func newLabel(in account: Account) -> some View {
        Button { edit(.new(account: account.id, thread: nil)) } label: {
            HStack(spacing: 6) {
                Icon(.plus, size: 18)
                (account.kind.hasLabels ? Text("New label") : Text("New folder"))
                    .nimbraText(.subhead)
                    .lineLimit(1)
            }
            .foregroundStyle(Color.accent)
            .modifier(FolderChip(isMarked: false))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func edit(_ edit: LabelEdit) {
        bar.fold()
        labelEdit = edit
    }

    private func pick(_ list: ListChoice) {
        // The finger still sliding lifts on its own (`FolderTabs`).
        guard bar.isBrowsing else { return }
        bar.fold()
        actions.open(list)
    }
}

/// A label's menu: Edit…, New label inside… and Delete label… (folder, on IMAP and Microsoft
/// accounts).
private struct LabelMenu: View {
    let label: MailLabel
    let account: Account
    let edit: (LabelEdit) -> Void

    var body: some View {
        let hasLabels = account.kind.hasLabels
        Button { edit(.rename(label, account: account.id)) } label: {
            Label { Text("Edit…") } icon: { Icon(.pen) }
        }
        Button { edit(.new(account: account.id, thread: nil, inside: label.name)) } label: {
            Label { hasLabels ? Text("New label inside…") : Text("New folder inside…") } icon: { Icon(.plus) }
        }
        Button(role: .destructive) { edit(.delete(label, account: account.id)) } label: {
            Label { hasLabels ? Text("Delete label…") : Text("Delete folder…") } icon: { Icon(.trash) }
        }
    }
}

private struct FolderChip: ViewModifier {
    let isMarked: Bool

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 14)
            .frame(minHeight: 40)
            .background { Capsule().fill(isMarked ? Color.surfaceSelected : Color.textPrimary.opacity(0.05)) }
            .contentShape(.capsule)
    }
}

/// Tells the bar where a folder is on screen, for the finger sliding over it.
private struct FolderSpot: ViewModifier {
    let bar: PhoneTabBar
    let list: ListChoice
    var isLabel = false

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                bar.spots[list] = PhoneTabBar.Spot(frame: $0, isLabel: isLabel)
            }
            .onDisappear { bar.spots[list] = nil }
    }
}
