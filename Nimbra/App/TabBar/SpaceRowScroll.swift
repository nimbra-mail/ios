import Foundation

/// The row of Spaces' own scrolling: by hand (stiffer past an end), coasting after a flick,
/// back from past an end, to a Space, or pushed by a finger resting at an edge. The row
/// opens out of a round button and scrolls under a finger sliding along it, which a scroll
/// view can do neither of.
nonisolated struct SpaceRowScroll: Equatable, Sendable {
    private(set) var offset: CGFloat = 0
    private(set) var velocity: CGFloat = 0
    /// Where it is going by itself.
    private(set) var goal: CGFloat?
    /// As far as it scrolls (`SpaceRow.limit`).
    var limit: CGFloat = 0

    /// What the row shows past an end at most.
    static let overscroll: CGFloat = 30

    /// The offset as drawn.
    var shown: CGFloat { min(limit + Self.overscroll, max(-Self.overscroll, offset)) }

    /// At once.
    mutating func jump(to offset: CGFloat) {
        self.offset = clamped(offset)
        velocity = 0
        goal = nil
    }

    /// Gliding there with each `step`.
    mutating func glide(to offset: CGFloat) {
        velocity = 0
        goal = clamped(offset)
    }

    /// Where it stands: a finger caught it.
    mutating func hold() {
        velocity = 0
        goal = nil
    }

    /// The finger moved the row on by `distance`.
    mutating func drag(by distance: CGFloat) {
        hold()
        let isPast = offset < 0 || offset > limit
        offset += distance * (isPast ? 0.35 : 1)
    }

    /// The finger let go, the row moving at `velocity`.
    mutating func release(velocity: CGFloat) {
        goal = nil
        self.velocity = velocity
    }

    /// `seconds` on, `push` being the speed a finger at an edge gives it. False once at rest.
    mutating func step(_ seconds: TimeInterval, push: CGFloat = 0) -> Bool {
        let time = CGFloat(seconds)
        let ease = 1 - exp(-time * 20)
        if push != 0 {
            hold()
            offset = clamped(offset + push * time)
            return true
        }
        if let goal {
            let end = clamped(goal)
            offset += (end - offset) * ease
            guard abs(end - offset) < 0.3 else { return true }
            offset = end
            self.goal = nil
            return false
        }
        offset += velocity * time
        velocity *= exp(-time * 4.5)
        let end = clamped(offset)
        if end != offset {
            velocity *= exp(-time * 20)
            offset += (end - offset) * ease
            if abs(end - offset) < 0.3 { offset = end }
        }
        guard abs(velocity) < 4, end == offset else { return true }
        velocity = 0
        return false
    }

    private func clamped(_ value: CGFloat) -> CGFloat { min(limit, max(0, value)) }
}
