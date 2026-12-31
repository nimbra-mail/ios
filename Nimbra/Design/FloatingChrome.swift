import SwiftUI
import UIKit

/// The glass row over the top of the Inbox's stack: the Inbox's account, title, Search and
/// More, or a thread's Back, arrows and Star. One row for the whole stack, drawn over it
/// (`InboxHeaderRow`), so on a push or pop its glass stays where it is and morphs between
/// the two pages' controls while the pages slide beneath: the account into Back, Search into
/// the arrows and More into Star, the title fading out.
///
/// Each page says what the row shows as it comes up (`inboxHeader(_:)` and
/// `floatingChrome(thread:first:second:)`), from UIKit's appearance calls, so the morph
/// starts with the push or pop and goes back with a cancelled edge swipe. A thread hands
/// its buttons to the row (`InboxHeader`); they are drawn there, in the stack's
/// environment.
///
/// Not an item of the navigation bar: UIKit builds a pushed page's bar items again once the
/// push has ended, and two pages' items never share one glass container. The bar stays on
/// the iPhone's pages, empty, and lets touches through to the page under it. In a Duo
/// column the empty bar can collapse, so the page reserves the overlay's measured height.
/// The system Back is hidden (the row's Back pops the page, and `SwipeBack` keeps the edge swipe).
///
/// Outside the Inbox's stack (a thread from Mailboxes or Search) there is no row: the thread
/// keeps the system's Back and puts its arrows and Star in the bar. Search's stack draws the
/// subject over its bar (`BarSubjectRow`), so it comes and goes as in the Inbox's row.
enum FloatingChrome {
    /// The kit's Glass Button, which the account avatar matches.
    static let itemSize: CGFloat = GlassIconButton.size
    static let glyphSize: CGFloat = 20
    /// From the screen's edges, level with the system bar's items.
    static let margin: CGFloat = 16
    /// Between two glass buttons side by side (Search and More, a thread's arrows and Star).
    static let itemGap: CGFloat = 12
    /// A thread's two arrows on one glass.
    static let pairWidth: CGFloat = 84
    /// What a thread's arrows and Star take on the right of its subject.
    static let threadTrailing: CGFloat = pairWidth + itemGap + itemSize
    /// Between the title and the buttons beside it.
    static let titleGap: CGFloat = 12
    /// Between the account and the title beside it, on a narrow screen (Figma: 📱 iPhone
    /// Duo, the account ending at 60 and the title at 66).
    static let narrowTitleGap: CGFloat = 6
    /// Narrower than this (an iPhone Duo's Split View half, its open portrait's list), the
    /// Inbox's row keeps the account, the title beside it and Search; every iPhone is as
    /// wide or wider.
    static let narrowWidth: CGFloat = 375
}

extension EnvironmentValues {
    /// The Inbox's header row is narrow (see `FloatingChrome.narrowWidth`).
    @Entry var inboxHeaderIsNarrow = false
    /// The Inbox's row leaves out the account (chosen beside it, on an iPhone Duo's
    /// Mailboxes); a thread still gets its Back there.
    @Entry var inboxHeaderHidesAccount = false
    /// Narrow, the title sits beside the account rather than centred (under 340 pt: an
    /// iPhone Duo's Split View half in portrait, its open portrait's list).
    @Entry var inboxHeaderTitleLeads = false
    /// A whole empty Inbox on the Duo has no account or chips over the sky.
    /// The layout supplies its Search and More controls.
    @Entry var inboxZeroIsBare = false
    /// The Duo cover and open landscape reader use the system's vertical toolbar items.
    @Entry var usesDuoSideReaderToolbar = false
    /// The unfolded Duo keeps Search and More in the Inbox column, even when empty.
    @Entry var showsDuoInboxListActions = false
    /// A stack drawing its threads' subject over the system bar (`BarSubjectRow`), for the
    /// animation the bar's own title has not.
    @Entry var barSubject: BarSubject?
}

/// The subject a thread in the system's bar shows once it has scrolled out of sight, for
/// the stack's `BarSubjectRow` to draw.
@Observable
final class BarSubject {
    fileprivate(set) var subject: String?
    /// Where the bar's arrows and Star are on screen (their middle), for the row to line up.
    fileprivate(set) var buttonsMidY: CGFloat?
    /// The thread that set it, so one popped late never clears the next one's.
    @ObservationIgnored fileprivate var owner: MailThread.ID?
}

/// A thread's subject over a stack's system bar, between Back and the arrows: up out of
/// a blur as it scrolls under the bar, back down as it returns, as the Inbox's row draws it.
struct BarSubjectRow: View {
    let bar: BarSubject
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the row's top is on screen, to line it up with the bar's buttons.
    @State private var top: CGFloat?

    var body: some View {
        ZStack(alignment: .top) {
            // The row's top, measured where it is laid (the padding below never moves it).
            Color.clear
                .frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top = $0 }
            ZStack {
                if let subject = bar.subject {
                    NavTitle(title: Text(verbatim: subject))
                        .id(subject)
                        .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace(.upUp)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35), value: bar.subject)
            // Clear of Back on the left and the arrows and Star on the right, as in the Inbox's row.
            .padding(.leading, FloatingChrome.itemSize + FloatingChrome.titleGap)
            .padding(.trailing, FloatingChrome.threadTrailing + FloatingChrome.titleGap)
            .frame(height: FloatingChrome.itemSize)
            .padding(.horizontal, FloatingChrome.margin)
            // Level with the bar's buttons, wherever the bar sets them (a sheet sets them
            // lower than its safe area's top, by more on the iPhone than on the iPad).
            .padding(.top, inset)
        }
        .allowsHitTesting(false)
    }

    private var inset: CGFloat {
        guard let top, let buttons = bar.buttonsMidY else { return 0 }
        return max(0, buttons - FloatingChrome.itemSize / 2 - top)
    }
}

extension AppModel {
    /// The whole Inbox is empty and listed (not just one of its categories).
    var isWholeInboxZero: Bool {
        split == nil && inboxThreads.isEmpty && inboxListing?.isListed == true && inboxAccountsToSignIn.isEmpty
    }
}

/// What the Inbox's header row shows.
nonisolated enum InboxHeaderContent: Equatable {
    /// The Inbox's account, title, Search and More.
    case list
    /// A thread's Back, arrows and Star.
    case thread(MailThread.ID)
    /// Gatekeeper's Back and title.
    case gatekeeper
    /// An open group's Back and title: whom its conversations are with.
    case senderGroup(String, spoken: String)

    /// A page under the Inbox's list with Back and a title only.
    var isTitled: Bool {
        switch self {
        case .gatekeeper, .senderGroup: true
        case .list, .thread: false
        }
    }
}

/// The Inbox's header row's state: what it shows, and each thread's trailing views as that
/// thread last drew them.
@Observable
final class InboxHeader {
    /// The Duo's columns reserve the row themselves, since their empty navigation bar can collapse.
    let reservesSpace: Bool
    /// The overlay's actual height, including its title at larger text sizes.
    var reservedHeight = FloatingChrome.itemSize

    init(reservesSpace: Bool = false) {
        self.reservesSpace = reservesSpace
    }

    private(set) var shown: InboxHeaderContent = .list
    /// Each thread's views. Not observed itself: threads hand theirs over while SwiftUI
    /// updates them, and a read there would subscribe the thread to its own write (an
    /// endless update). `barsVersion` is.
    @ObservationIgnored private var bars: [MailThread.ID: Bar] = [:]
    /// Set (never read) on every change to `bars`.
    private var barsVersion = 0
    @ObservationIgnored private var nextVersion = 0
    /// The morph running now, for a thread's views arriving after it began.
    @ObservationIgnored private var morph: (animation: Animation, ends: Date)?
    /// `shown`, read without observing it (pages read it as SwiftUI updates them).
    @ObservationIgnored private var current: InboxHeaderContent = .list

    struct Bar {
        /// The thread's driver: a thread popped late never removes the views of the same
        /// thread pushed again.
        let owner: ObjectIdentifier
        /// In the first trailing glass (the arrows), and the second (Star).
        let first: AnyView
        let second: AnyView
        /// The thread's subject once it has scrolled under the row; nil while it shows.
        let title: String?
    }

    /// Shows `content`, morphing alongside `coordinator`'s push or pop when there is one
    /// (at once otherwise).
    ///
    /// The morph starts on the next turn of the run loop, after the update that pushed or
    /// popped the page: changed inside that update, the outgoing glass left at once instead
    /// of morphing.
    func show(_ content: InboxHeaderContent, alongside coordinator: UIViewControllerTransitionCoordinator?) {
        guard content != current else { return }
        current = content
        guard let coordinator, coordinator.isAnimated else {
            morph = nil
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { shown = content }
            return
        }
        DispatchQueue.main.async { [self] in
            // A later page (a fast tap back) has taken over.
            guard current == content else { return }
            let animation = Self.animation
            morph = (animation, .now + Self.duration)
            withAnimation(animation) { shown = content }
        }
    }

    /// The views of the thread `id`, as it last drew them.
    func bar(for id: MailThread.ID) -> Bar? {
        _ = barsVersion
        return bars[id]
    }

    fileprivate func setBar(_ bar: Bar, for id: MailThread.ID, transaction: Transaction) {
        bars[id] = bar
        // A thread's views arriving while its morph runs (once its messages load) join the
        // morph instead of popping in.
        if transaction.animation == nil, !transaction.disablesAnimations, current == .thread(id),
           let morph, morph.ends > .now {
            withAnimation(morph.animation) { bumpVersion() }
        } else {
            withTransaction(transaction) { bumpVersion() }
        }
    }

    fileprivate func removeBar(for id: MailThread.ID, owner: ObjectIdentifier) {
        guard bars[id]?.owner == owner else { return }
        bars[id] = nil
        bumpVersion()
    }

    private func bumpVersion() {
        nextVersion &+= 1
        barsVersion = nextVersion
    }

    /// Shorter than the push (0.5 s), so it is done as the thread lands.
    private static let duration: TimeInterval = 0.3

    /// A spring without bounce; a short crossfade with Reduce Motion.
    private static var animation: Animation {
        if UIAccessibility.isReduceMotionEnabled { return .easeInOut(duration: 0.25) }
        return .spring(duration: duration, bounce: 0)
    }
}

extension View {
    /// What the Inbox's header row shows while this page is up (the list): set as the page
    /// starts to appear. The page's own bar keeps no items or title.
    func inboxHeader(_ content: InboxHeaderContent) -> some View {
        modifier(InboxHeaderPage(content: content))
    }

    /// A thread's top bar: in the Inbox, the header row's Back, `first` and `second` (the
    /// bar stays, empty); elsewhere, the system's Back and the two on their glass in the bar.
    /// Each is a button or a menu whose label is a `ChromeIcon`; the glass is the row's.
    /// `title`, the subject once it has scrolled out of sight, sits between them on one line.
    func floatingChrome<First: View, Second: View>(
        thread: MailThread.ID,
        title: String?,
        @ViewBuilder first: () -> First,
        @ViewBuilder second: () -> Second
    ) -> some View {
        modifier(FloatingChromeModifier(thread: thread, title: title, first: first(), second: second()))
    }
}

private struct InboxHeaderPage: ViewModifier {
    @Environment(InboxHeader.self) private var header: InboxHeader?
    let content: InboxHeaderContent

    func body(content page: Content) -> some View {
        page
            // The row has Back; the edge swipe stays (`SwipeBack`).
            .navigationBarBackButtonHidden(content != .list)
            .emptyInboxBar(header: header)
            .background {
                InboxHeaderDriver(header: header, content: content, buttons: nil, title: nil)
            }
    }
}

private struct FloatingChromeModifier<First: View, Second: View>: ViewModifier {
    let thread: MailThread.ID
    let title: String?
    let first: First
    let second: Second
    @Environment(InboxHeader.self) private var header: InboxHeader?
    @Environment(\.barSubject) private var barSubject
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        if let header {
            content
                .navigationBarTitleDisplayMode(.inline)
                .navigationBarBackButtonHidden()
                .emptyInboxBar(header: header)
                // VoiceOver's scrub goes back, as with the bar's Back.
                .accessibilityAction(.escape) { dismiss() }
                .background {
                    InboxHeaderDriver(header: header, content: .thread(thread), buttons: (AnyView(first), AnyView(second)), title: title)
                }
        } else {
            content
                .toolbarRole(.editor)
                // The stack draws the subject itself when it can (`BarSubjectRow`).
                .navigationTitle(Text(verbatim: barSubject == nil ? title ?? "" : ""))
                .onChange(of: title, initial: true) { _, title in
                    guard let barSubject else { return }
                    barSubject.owner = thread
                    barSubject.subject = title
                }
                .onDisappear {
                    guard let barSubject, barSubject.owner == thread else { return }
                    barSubject.owner = nil
                    barSubject.subject = nil
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        HStack(spacing: FloatingChrome.itemGap) {
                            first.chromeGlass(width: FloatingChrome.pairWidth)
                            second.chromeGlass()
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midY } action: { midY in
                            if barSubject?.buttonsMidY != midY { barSubject?.buttonsMidY = midY }
                        }
                    }
                    .sharedBackgroundVisibility(.hidden)
                }
        }
    }
}

private extension View {
    @ViewBuilder func emptyInboxBar(header: InboxHeader?) -> some View {
        if let header, header.reservesSpace {
            toolbar(.hidden, for: .navigationBar)
                .safeAreaPadding(.top, header.reservedHeight)
        } else {
            toolbar { EmptyPrincipal() }
        }
    }
}

/// An empty item of the page's own: keeps the bar's title out of the row's middle.
private struct EmptyPrincipal: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityHidden(true)
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

// MARK: Row

/// The Inbox's header row, over the stack (see `InboxHeader`): three glass circles that
/// stay where they are, the account's (Back's on a thread), Search's (the arrows') and More's (Star's),
/// with the title between them. On a push or pop each circle's glyph blurs into the next
/// page's and the title blurs out or in; with Reduce Motion they crossfade.
struct InboxHeaderRow<ListLeading: View, ListTitle: View, ListFirst: View, ListSecond: View>: View {
    let header: InboxHeader
    /// The list uses the Duo cover's native side toolbar for Search and More.
    var listActionsOnSide = false
    let back: () -> Void
    @ViewBuilder var listLeading: ListLeading
    @ViewBuilder var listTitle: ListTitle
    @ViewBuilder var listFirst: ListFirst
    @ViewBuilder var listSecond: ListSecond

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.inboxHeaderIsNarrow) private var isNarrow
    @Environment(\.inboxHeaderHidesAccount) private var hidesAccount
    @Environment(\.inboxHeaderTitleLeads) private var titleLeads
    @Environment(\.inboxZeroIsBare) private var zeroIsBare
    @Environment(\.showsDuoInboxListActions) private var showsDuoInboxListActions
    @Environment(\.barNamesFolder) private var barNamesFolder
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if header.reservesSpace {
                row
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: FloatingChrome.itemSize)
            } else {
                row.frame(height: FloatingChrome.itemSize)
            }
        }
        // Level with the bar's items: under the status bar, inside the screen's margins.
        .padding(.horizontal, FloatingChrome.margin)
        .tint(Color.textPrimary)
        .accessibilityElement(children: .contain)
    }

    /// Whether the original header would show only the title at bare Inbox zero.
    private var titleOnly: Bool {
        zeroIsBare && header.shown == .list && app.isWholeInboxZero
    }

    /// The iPhone's bar has the list's Search, under the thumb.
    private var searchIsBelow: Bool { barNamesFolder && header.shown == .list }

    private var hidesListActions: Bool {
        header.shown.isTitled || (titleOnly && !showsDuoInboxListActions) || (listActionsOnSide && header.shown == .list)
    }

    @ViewBuilder
    private var row: some View {
        if header.reservesSpace, dynamicTypeSize.isAccessibilitySize, header.shown == .list {
            // Give the title and date the column's full width at accessibility sizes.
            VStack(spacing: FloatingChrome.titleGap) {
                if !titleOnly || showsDuoInboxListActions { controls }
                title.frame(maxWidth: .infinity)
            }
        } else if showsDuoInboxListActions && isNarrow && header.shown == .list {
            HStack(spacing: FloatingChrome.itemGap) {
                if !hidesAccount && !titleOnly {
                    slot { leading }
                }
                title.frame(maxWidth: .infinity, alignment: .leading)
                slot { first }
                slot { second }
            }
        } else {
            ZStack {
                controls
                if case .thread = header.shown {
                    title
                        .padding(.leading, FloatingChrome.itemSize + FloatingChrome.titleGap)
                        .padding(.trailing, FloatingChrome.threadTrailing + FloatingChrome.titleGap)
                } else if listActionsOnSide && header.shown == .list {
                    title.padding(.horizontal, FloatingChrome.itemSize + FloatingChrome.titleGap)
                } else if isNarrow && titleLeads {
                    // Beside the account, as there is no room to centre it.
                    title
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, FloatingChrome.itemSize + FloatingChrome.narrowTitleGap)
                        .padding(.trailing, FloatingChrome.itemSize + FloatingChrome.titleGap)
                } else if isNarrow {
                    // Centred between the account and Search.
                    title
                        .padding(.horizontal, FloatingChrome.itemSize + FloatingChrome.titleGap)
                } else {
                    title
                        .padding(.horizontal, 2 * FloatingChrome.itemSize + FloatingChrome.itemGap + FloatingChrome.titleGap)
                }
            }
        }
    }

    private var controls: some View {
        HStack(spacing: FloatingChrome.itemGap) {
            if (hidesAccount || titleOnly) && header.shown == .list {
                // Its place kept, so the title stays centred.
                placeholder
            } else {
                slot { leading }
            }
            Spacer(minLength: 0)
            if hidesListActions {
                placeholder
            } else if !searchIsBelow {
                slot(width: firstWidth) { first }
            }
            // A narrow phone's Inbox leaves out More; the unfolded Duo keeps it.
            if hidesListActions {
                placeholder
            } else if showsDuoInboxListActions || searchIsBelow || !(isNarrow && header.shown == .list) {
                slot { second }
            }
        }
    }

    /// Search's circle widens for a thread's two arrows.
    private var firstWidth: CGFloat {
        if case .thread = header.shown { FloatingChrome.pairWidth } else { FloatingChrome.itemSize }
    }

    private var placeholder: some View {
        Color.clear.frame(width: FloatingChrome.itemSize, height: FloatingChrome.itemSize)
    }

    /// One glass circle; what is in it changes with the page.
    @ViewBuilder
    private func slot(width: CGFloat = FloatingChrome.itemSize, @ViewBuilder _ content: () -> some View) -> some View {
        if header.reservesSpace {
            ZStack { content() }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .chromeGlass(width: width)
        } else {
            ZStack { content() }.chromeGlass(width: width)
        }
    }

    private var transition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }

    @ViewBuilder private var leading: some View {
        switch header.shown {
        case .list:
            listLeading.transition(transition)
        case .thread, .gatekeeper, .senderGroup:
            HeaderBackButton(action: back).transition(transition)
        }
    }

    @ViewBuilder private var title: some View {
        switch header.shown {
        case .list:
            listTitle.transition(transition)
        case .thread(let id):
            // The subject, once it has scrolled under the row: one line, cut short with "…".
            // It rises into place out of a blur as the subject goes under the row, and sinks
            // away as it comes back, with its own animation (the scroll that brings it has
            // none).
            let subject = header.bar(for: id)?.title
            ZStack {
                if let subject {
                    NavTitle(title: Text(verbatim: subject))
                        .id(subject)
                        .transition(titleTransition)
                }
            }
            // Its full place even while empty: collapsed, the leaving title was laid out
            // from its corner and jumped aside before it blurred away.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: isNarrow && titleLeads ? .leading : .center)
            .animation(Self.titleAnimation(reduceMotion: reduceMotion), value: subject)
            .transition(transition)
        case .gatekeeper:
            NavTitle(title: Text("Gatekeeper")).minimumScaleFactor(0.6).transition(transition)
        case .senderGroup(let name, let spoken):
            NavTitle(title: Text(verbatim: name)).minimumScaleFactor(0.6).transition(transition)
                .accessibilityLabel(Text(verbatim: spoken))
        }
    }

    /// The subject's way in and out of the row: up out of a blur, or a crossfade with
    /// Reduce Motion.
    private var titleTransition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace(.upUp))
    }

    private static func titleAnimation(reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.2) : .smooth(duration: 0.35)
    }

    @ViewBuilder private var first: some View {
        switch header.shown {
        case .list:
            listFirst.transition(transition)
        case .thread(let id):
            if let bar = header.bar(for: id) {
                bar.first.id(id).transition(transition)
            }
        case .gatekeeper, .senderGroup:
            EmptyView()
        }
    }

    @ViewBuilder private var second: some View {
        switch header.shown {
        case .list:
            listSecond.transition(transition)
        case .thread(let id):
            if let bar = header.bar(for: id) {
                bar.second.id(id).transition(transition)
            }
        case .gatekeeper, .senderGroup:
            EmptyView()
        }
    }
}

extension View {
    /// A 44 pt circle of Liquid Glass (a capsule when wider) under this view, answering a touch itself, as the
    /// system's glass buttons do.
    func chromeGlass(width: CGFloat = FloatingChrome.itemSize) -> some View {
        frame(width: width, height: FloatingChrome.itemSize)
            .contentShape(.capsule)
            .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// A kit glyph filling a 44 pt glass button: the label of the header row's buttons and
/// menus, which take the plain style (no dimming over the glass).
struct ChromeIcon: View {
    let icon: NimbraIcon
    var color = Color.textPrimary
    var width = FloatingChrome.itemSize

    var body: some View {
        Icon(icon, size: FloatingChrome.glyphSize)
            .foregroundStyle(color)
            .frame(width: width, height: FloatingChrome.itemSize)
            .contentShape(.capsule)
    }
}

/// The row's Back: the kit's glyph.
private struct HeaderBackButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ChromeIcon(icon: .back)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Back"))
    }
}

// MARK: Driver

/// Tells the header row what to show as its page starts to appear (a push to it, a pop back
/// to it, a cancelled swipe away from it), and hands it a thread's views as they change. On
/// a thread it also lets touches through the empty navigation bar and keeps the edge swipe
/// working without the bar's Back. A child controller of the page's, so UIKit hands it the
/// page's appearance calls.
private struct InboxHeaderDriver: UIViewControllerRepresentable {
    let header: InboxHeader?
    let content: InboxHeaderContent
    let buttons: (first: AnyView, second: AnyView)?
    let title: String?

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.header = header
        // A group's count changes while its page is up: the row follows.
        let retitled = if case .senderGroup = content { controller.content != content && controller.viewIfLoaded?.window != nil } else { false }
        controller.content = content
        if retitled { header?.show(content, alongside: nil) }
        if case .thread(let id) = content, let buttons, let header {
            header.setBar(
                .init(owner: ObjectIdentifier(controller), first: buttons.first, second: buttons.second, title: title),
                for: id,
                transaction: context.transaction
            )
        }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        if case .thread(let id) = controller.content {
            controller.header?.removeBar(for: id, owner: ObjectIdentifier(controller))
        }
    }

    final class Controller: UIViewController {
        weak var header: InboxHeader?
        var content: InboxHeaderContent = .list

        private var hasRow: Bool {
            content != .list
        }

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
        }

        /// The stack's child this page is (SwiftUI's hosting controller).
        private var page: UIViewController? { stackChild(of: self) }

        /// That page, kept for a thread leaving it for the next one, already out of it.
        private weak var ownPage: UIViewController?

        /// The next thread has taken this one's place in the same page: the bar and the swipe
        /// are its own now.
        private var isReplaced: Bool {
            guard let ownPage, navigation?.topViewController === ownPage else { return false }
            return Self.hasRow(ownPage, besides: self)
        }

        /// A popped page has left its stack by `viewDidDisappear`.
        private weak var navigation: UINavigationController?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            navigation = page?.parent as? UINavigationController
            ownPage = page
            // With the push or pop that brings the page up, from its start; a cancelled
            // swipe away from it brings it up again. The stack's coordinator: a pushed
            // page's driver is added while the push starts, and is told it appears without
            // animation.
            header?.show(content, alongside: navigation?.transitionCoordinator ?? page?.transitionCoordinator)
            guard hasRow else { return }
            navigation.map { Self.barTakesTouches(false, in: $0) }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            header?.show(content, alongside: nil)
            guard hasRow, let navigation else { return }
            Self.barTakesTouches(false, in: navigation)
            SwipeBack.install(on: navigation)
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            // The next page's own bar takes touches again; a page with the row coming up
            // turns this off again just after.
            guard hasRow, !isReplaced else { return }
            navigation.map { Self.barTakesTouches(true, in: $0) }
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            guard hasRow, let navigation, !isReplaced else { return }
            // Popped, or another page over it: the stack's own swipe again (a thread puts
            // this back as it appears).
            SwipeBack.uninstall(from: navigation)
            if let top = navigation.topViewController, top !== page, !Self.hasRow(top) {
                Self.barTakesTouches(true, in: navigation)
            }
        }

        /// The empty bar over the page's top lets touches through. Its content, not the bar
        /// itself: the stack turns the bar's own flag off for each push and pop and puts
        /// back what it was before.
        private static func barTakesTouches(_ takes: Bool, in navigation: UINavigationController) {
            for view in navigation.navigationBar.subviews where view.isUserInteractionEnabled != takes {
                view.isUserInteractionEnabled = takes
            }
        }

        private static func hasRow(_ controller: UIViewController, besides other: Controller? = nil) -> Bool {
            controller.children.contains { $0 !== other && (($0 as? Controller)?.hasRow == true || hasRow($0, besides: other)) }
        }
    }
}

/// The child of a navigation stack that `controller` is in (SwiftUI's hosting controller
/// for the page).
func stackChild(of controller: UIViewController) -> UIViewController? {
    var current: UIViewController? = controller
    while let candidate = current {
        if candidate.parent is UINavigationController { return candidate }
        current = candidate.parent
    }
    return nil
}

/// The edge swipe on a page that hides the bar's Back (which turns the swipe off): the
/// stack's pop gestures, allowed whenever there is a page to go back to. The stack's own
/// delegate comes back once no such page is showing.
private final class SwipeBack: NSObject, UIGestureRecognizerDelegate {
    private static let shared = SwipeBack()
    private static var originals: [ObjectIdentifier: WeakDelegate] = [:]

    /// The edge swipe and iOS 26's swipe from anywhere on the page.
    private static func gestures(of navigation: UINavigationController) -> [UIGestureRecognizer] {
        [navigation.interactivePopGestureRecognizer, navigation.interactiveContentPopGestureRecognizer].compactMap(\.self)
    }

    static func install(on navigation: UINavigationController) {
        for gesture in gestures(of: navigation) where gesture.delegate !== shared {
            originals[ObjectIdentifier(gesture)] = WeakDelegate(value: gesture.delegate)
            gesture.delegate = shared
        }
    }

    static func uninstall(from navigation: UINavigationController) {
        for gesture in gestures(of: navigation) where gesture.delegate === shared {
            gesture.delegate = originals.removeValue(forKey: ObjectIdentifier(gesture))?.value
        }
    }

    func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        guard let navigation = Self.navigation(of: gesture) else { return false }
        return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil
    }

    private static func navigation(of gesture: UIGestureRecognizer) -> UINavigationController? {
        var responder: UIResponder? = gesture.view
        while let current = responder {
            if let navigation = current as? UINavigationController { return navigation }
            responder = current.next
        }
        return nil
    }

    private struct WeakDelegate {
        weak var value: UIGestureRecognizerDelegate?
    }
}
