import SwiftUI
import UIKit

/// A blur lighter than the system's materials, which hide even the shapes behind them, and
/// without their tint: the system's own blur, stopped part of the way.
struct LightBlur: UIViewRepresentable {
    /// Of the system's blur, 0 to 1.
    let amount: CGFloat
    /// Whether it shows: set while hidden, the blur would come up whole.
    let isShown: Bool

    func makeUIView(context: Context) -> LightBlurView { LightBlurView(amount: amount) }
    func updateUIView(_ view: LightBlurView, context: Context) { view.isShown = isShown }
}

final class LightBlurView: UIVisualEffectView {
    private let amount: CGFloat
    private var animator: UIViewPropertyAnimator?

    var isShown = false {
        didSet {
            guard isShown != oldValue else { return }
            // Once SwiftUI has shown it, out of the animation it shows it with.
            DispatchQueue.main.async { [weak self] in self?.stopPartWay() }
        }
    }

    init(amount: CGFloat) {
        self.amount = amount
        super.init(effect: nil)
        isUserInteractionEnabled = false
        // Coming back to the app ends the stopped animation, at its full blur.
        NotificationCenter.default.addObserver(self, selector: #selector(stopPartWay), name: UIApplication.willEnterForegroundNotification, object: nil)
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: LightBlurView, _) in view.stopPartWay() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { end() } else { stopPartWay() }
    }

    @objc private func stopPartWay() {
        guard window != nil, isShown else { return }
        end()
        effect = nil
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in
            self?.effect = UIBlurEffect(style: .regular)
        }
        animator.pausesOnCompletion = true
        animator.fractionComplete = amount
        self.animator = animator
    }

    private func end() {
        animator?.stopAnimation(true)
        animator = nil
    }
}
