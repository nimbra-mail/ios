import SwiftUI

/// What the phone's bar does with its folder button.
struct FolderActions {
    /// The place open now.
    let current: ListChoice
    let open: (ListChoice) -> Void
    let search: () -> Void
    let compose: () -> Void
}

/// The bar's pill on the iPhone: a button that names the folder open and brings the others up
/// (`FolderPanel`), then Search and Compose. A tap opens the panel; a finger that holds it, or
/// goes up from it, picks the folder it lifts on. Folded beside the open Spaces, it is that
/// folder's icon.
struct FolderTabs: View {
    let bar: PhoneTabBar
    let geometry: TabBarGeometry
    let progress: CGFloat
    let actions: FolderActions
    /// Where reading starts: the bar itself is laid out left to right.
    let direction: LayoutDirection
    /// Too narrow for a name.
    let isIconOnly: Bool

    @Environment(AppModel.self) private var app
    private static let iconSize: CGFloat = 22

    var body: some View {
        let span = geometry.tabs(progress)
        let early = TabBarGeometry.early(progress)
        let pill = placed(geometry.folderPill(progress), in: span.width)
        ZStack(alignment: .topLeading) {
            Capsule()
                .fill(Color.surfaceSelected)
                .frame(width: pill.width, height: TabBarGeometry.height - 2 * TabBarGeometry.inset)
                .offset(x: pill.x, y: TabBarGeometry.inset)
                .opacity(early)
            folder(width: pill.width, early: early)
                .offset(x: pill.x)
            action(.search, Text("Search"), at: 0, in: span.width, do: actions.search)
                .opacity(early)
            action(.compose, Text("Compose"), at: 1, in: span.width, do: actions.compose)
                .opacity(early)
        }
        .frame(width: span.width, height: TabBarGeometry.height, alignment: .topLeading)
        .clipShape(.capsule)
        .contentShape(.capsule)
        // The panel is there in its place.
        .animation(PhoneTabBar.panelFade(isUp: bar.isBrowsing)) { $0.opacity(bar.isBrowsing ? 0 : 1) }
        .glassEffect(bar.isBrowsing ? .identity : .regular.interactive(), in: .capsule)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(bar.isBrowsing)
        .offset(x: (bar.isButtonOnLeft(direction) ? span.mirrored(in: geometry.width) : span).x)
    }

    private func placed(_ span: BarSpan, in container: CGFloat) -> BarSpan {
        direction == .rightToLeft ? span.mirrored(in: container) : span
    }

    private func folder(width: CGFloat, early: CGFloat) -> some View {
        let name = app.folderName(actions.current)
        return Button {
            // The finger that held it lifts: the folders stay up, to be tapped.
            if bar.isOpen { bar.fold() } else { bar.browse() }
        } label: {
            ZStack {
                HStack(spacing: 5) {
                    if isIconOnly {
                        Icon(app.folderIcon(actions.current), size: Self.iconSize)
                    } else {
                        Text(verbatim: name)
                            .nimbraText(.subheadMedium)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .contentTransition(.opacity)
                    }
                    Icon(.up, size: 16)
                }
                .padding(.horizontal, 12)
                .opacity(early)
                Icon(app.folderIcon(actions.current), size: 24)
                    .opacity(TabBarGeometry.late(progress))
            }
            .environment(\.layoutDirection, direction)
            .foregroundStyle(Color.textPrimary)
            .frame(width: width, height: TabBarGeometry.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highPriorityGesture(slide, isEnabled: !bar.isOpen)
        .simultaneousGesture(hold, isEnabled: !bar.isOpen)
        .animation(PhoneTabBar.highlightAnimation, value: actions.current)
        .accessibilityLabel(bar.isOpen ? Text("Show tabs", comment: "The bar with the Spaces open: VoiceOver on the folded tabs' one icon, which brings the tabs back.") : Text("Mailboxes"))
        .accessibilityValue(Text(verbatim: name))
        .accessibilityShowsLargeContentViewer {
            Label { Text(verbatim: name) } icon: { Image(app.folderIcon(actions.current).rawValue) }
        }
    }

    private func action(_ icon: NimbraIcon, _ title: Text, at index: Int, in width: CGFloat, do run: @escaping () -> Void) -> some View {
        let place = placed(geometry.folderAction(index, progress), in: width)
        return Button {
            bar.lower()
            run()
        } label: {
            Icon(icon, size: Self.iconSize)
                .foregroundStyle(Color.textPrimary)
                .frame(width: place.width, height: TabBarGeometry.height)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(!bar.isOpen)
        .accessibilityLabel(title)
        .accessibilityHidden(bar.isOpen)
        .accessibilityShowsLargeContentViewer { Label { title } icon: { Image(icon.rawValue) } }
        .offset(x: place.x)
    }

    // MARK: The finger

    private var hold: some Gesture {
        LongPressGesture(minimumDuration: 0.22, maximumDistance: SpaceDrag.threshold)
            .onEnded { _ in bar.browse() }
    }

    private var slide: some Gesture {
        DragGesture(minimumDistance: SpaceDrag.threshold, coordinateSpace: .global)
            .onChanged { value in
                if !bar.isBrowsing {
                    // Along the bar, or down: nothing to bring up.
                    guard value.translation.height < 0, -value.translation.height > abs(value.translation.width) else { return }
                    bar.browse()
                }
                bar.browsed(to: value.location)
            }
            .onEnded { _ in
                if let list = bar.browseEnded() { actions.open(list) }
            }
    }
}
