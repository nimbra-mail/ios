import SwiftUI
import UIKit

extension View {
    /// A sideways swipe on this list, or two fingers on a trackpad, shows the next Space (to
    /// the left) or the one before, never round. `willStep` hears which way first.
    func stepsSpaces(willStep: @escaping (Int) -> Void = { _ in }) -> some View {
        modifier(StepsSpaces(willStep: willStep))
    }
}

private struct StepsSpaces: ViewModifier {
    let willStep: (Int) -> Void
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.gesture(SpaceSwipe(isEnabled: app.spaces.count > 1) { step in
            willStep(step)
            Task { await app.stepSpace(by: step) }
        })
    }
}

/// UIKit's pan, which starts only sideways: a scroll stays the list's, and a row under the
/// swipe is let go rather than opened as the finger lifts.
private struct SpaceSwipe: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    let step: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.allowedScrollTypesMask = .continuous
        pan.delegate = context.coordinator
        pan.isEnabled = isEnabled
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        pan.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        guard pan.state == .ended else { return }
        let moved = pan.translation(in: pan.view)
        guard let by = SpaceStep.of(moved) else { return }
        step(by)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            guard let pan = recognizer as? UIPanGestureRecognizer else { return true }
            let speed = pan.velocity(in: pan.view)
            return abs(speed.x) > 2 * abs(speed.y)
        }
    }
}

/// Which way a swipe steps: mostly sideways, and far enough to mean it.
nonisolated enum SpaceStep {
    static let distance: CGFloat = 80

    static func of(_ moved: CGPoint) -> Int? {
        guard abs(moved.x) > distance, abs(moved.x) > 2 * abs(moved.y) else { return nil }
        return moved.x < 0 ? 1 : -1
    }
}
