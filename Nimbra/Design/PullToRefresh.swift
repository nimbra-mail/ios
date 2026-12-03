import SwiftUI

extension View {
    /// Pull to refresh, Nimbra's own (`PullToRefresh`) in place of the system's spinner, on a
    /// scroll view. `action` checks for mail and says how many threads came in (nil when it
    /// cannot tell).
    /// `pulled` follows how far the list is pulled down, the space held open while checking
    /// included, for what sits behind it to come down with it (Inbox zero's words).
    func pullToRefresh(pulled: Binding<CGFloat>? = nil, _ action: @escaping () async -> Int?) -> some View {
        modifier(PullToRefresh(action: action, pulled: pulled))
    }
}

/// As the list is pulled down, a glass circle with the inbox glyph comes out from under the
/// bar and a ring in the brand's colors draws around it; past the point where letting go
/// checks the mail, the glyph gives a little jump and a tap is felt. Let go, the list keeps
/// the circle in sight while the ring spins ("Checking mail"), then a check mark says how it
/// went ("Up to date", "3 new") with a success tap, and the list slides back up.
///
/// VoiceOver checks with the scroll view's "Check for new mail" action. With Reduce Motion
/// the ring does not spin.
struct PullToRefresh: ViewModifier {
    let action: () async -> Int?
    var pulled: Binding<CGFloat>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How far past its top the list is pulled.
    @State private var pull: CGFloat = 0
    @State private var isDragging = false
    @State private var phase = Phase.idle
    /// The space kept open above the list: all of `held` while checking, closing on its
    /// own curve once done, so the list glides back up instead of jumping.
    @State private var hold: CGFloat = 0

    enum Phase: Equatable {
        case idle
        case checking
        /// How many threads came in, when known.
        case done(Int?)
    }

    /// Pulled this far, letting go checks the mail.
    static let threshold: CGFloat = 88
    /// The space the list keeps open above it while checking.
    static let held: CGFloat = 84

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
            } action: { _, pulled in
                pull = pulled
            }
            .onScrollPhaseChange { old, new in
                isDragging = new == .interacting
                if old == .interacting, new != .interacting, pull >= Self.threshold, phase == .idle {
                    check()
                }
            }
            .contentMargins(.top, hold, for: .scrollContent)
            .onChange(of: gap, initial: true) { _, gap in pulled?.wrappedValue = gap }
            .overlay(alignment: .top) {
                indicator
                    .frame(height: max(gap, 0))
                    .frame(maxWidth: .infinity)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: isArmed) { _, armed in armed }
            .sensoryFeedback(.success, trigger: phase) { _, phase in
                if case .done = phase { true } else { false }
            }
            .accessibilityAction(named: Text("Check for new mail")) {
                if phase == .idle { check() }
            }
    }

    // MARK: The indicator

    /// The space open above the list: pulled, plus what is held while checking.
    private var gap: CGFloat {
        hold + pull
    }

    /// How far toward letting go checks it, 0 to 1.
    private var progress: CGFloat {
        min(pull / Self.threshold, 1)
    }

    /// While checking 1, then down to 0 as the held space closes: the circle fades and
    /// shrinks away with it.
    private var closing: CGFloat {
        min(1, hold / Self.held)
    }

    /// Pulled far enough, still held.
    private var isArmed: Bool {
        isDragging && phase == .idle && pull >= Self.threshold
    }

    private var indicator: some View {
        VStack(spacing: 8) {
            ZStack {
                Color.clear
                    .frame(width: Self.circle, height: Self.circle)
                    .glassEffect(.regular, in: .circle)
                ring
                glyph
            }
            .scaleEffect(phase == .idle ? 0.7 + 0.3 * progress : 0.7 + 0.3 * closing)
            label
        }
        .opacity(phase == .idle ? min(1, pull / (Self.threshold * 0.55)) : closing)
    }

    private var ring: some View {
        TimelineView(.animation(paused: phase != .checking || reduceMotion)) { timeline in
            let turn = phase == .checking && !reduceMotion
                ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9 * 360
                : 0
            Circle()
                .trim(from: 0, to: ringLength)
                .stroke(.brandRing, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(turn - 90))
                .frame(width: Self.circle - 6, height: Self.circle - 6)
        }
        .animation(.smooth(duration: 0.35), value: phase)
    }

    private var ringLength: CGFloat {
        switch phase {
        case .idle: progress * 0.999
        case .checking: 0.3
        case .done: 0.999
        }
    }

    private var glyph: some View {
        ZStack {
            if case .done = phase {
                Icon(.check, size: 18)
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
            } else {
                Icon(.inbox, size: 18)
                    .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
            }
        }
        .foregroundStyle(Color.textPrimary)
        // A little jump as letting go would check.
        .scaleEffect(isArmed && !reduceMotion ? 1.18 : 1)
        .animation(.spring(duration: 0.3, bounce: 0.55), value: isArmed)
        .animation(.smooth(duration: 0.3), value: phase)
    }

    private var label: some View {
        ZStack {
            labelText
                .nimbraText(.caption)
                .foregroundStyle(Color.textTertiary)
                .id(labelKey)
                .transition(reduceMotion ? .opacity : AnyTransition(.blurReplace))
        }
        .animation(.smooth(duration: 0.25), value: labelKey)
    }

    private var labelKey: String {
        switch phase {
        case .idle: progress < 1 ? "pull" : "release"
        case .checking: "checking"
        case .done(let new): "done\(new ?? -1)"
        }
    }

    private var labelText: Text {
        switch phase {
        case .idle: progress < 1 ? Text("Pull to check mail") : Text("Release to check mail")
        case .checking: Text("Checking mail")
        case .done(let new?) where new > 0: Text("\(new) new")
        case .done: Text("Up to date")
        }
    }

    // MARK: Checking

    private func check() {
        // The held space comes out of the pull: the scroll view reports its new offset a
        // frame later, and for that frame the gap would be `held` too tall, dropping the
        // outgoing "Release to check mail" onto the list.
        pull = max(0, pull - Self.held)
        hold = Self.held
        withAnimation(.smooth(duration: 0.3)) { phase = .checking }
        Task {
            let began = Date.now
            let new = await action()
            // Long enough to be seen, when the check is quick.
            let left = 0.8 - Date.now.timeIntervalSince(began)
            if left > 0 { try? await Task.sleep(for: .seconds(left)) }
            withAnimation(.smooth(duration: 0.3)) { phase = .done(new) }
            try? await Task.sleep(for: .seconds(0.9))
            await close()
            phase = .idle
        }
    }

    /// Closes the held space over a moment, easing out. Stepped frame by frame: a scroll
    /// view's content margins change at once even inside an animation.
    private func close() async {
        let start = hold
        let duration = reduceMotion ? 0.2 : 0.42
        let began = Date.now
        while true {
            let t = min(1, Date.now.timeIntervalSince(began) / duration)
            hold = start * pow(1 - t, 3)
            if t >= 1 { break }
            try? await Task.sleep(for: .milliseconds(8))
        }
        hold = 0
    }

    private static let circle: CGFloat = 44
}
