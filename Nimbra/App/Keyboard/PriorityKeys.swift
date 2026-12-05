import SwiftUI
import UIKit

/// Keys iPadOS keeps for itself unless a key command asks first: ⌫ and ⌦, the arrows (focus
/// and scrolling) and Esc. SwiftUI's shortcuts cannot ask (`wantsPriorityOverSystemBehavior`),
/// so these are UIKit's, on the window's root view controller, which every column and sheet
/// answers through. They are there only while they have something to do, so a key with no
/// action keeps its usual meaning.
struct PriorityKeys: UIViewRepresentable {
    struct Key: Hashable {
        let input: String
        var modifiers: UIKeyModifierFlags = []

        // UIKit's modifier flags are not Hashable: their raw value is.
        func hash(into hasher: inout Hasher) {
            hasher.combine(input)
            hasher.combine(modifiers.rawValue)
        }
    }

    /// What each key does; a key left out is not taken.
    let actions: [Key: () -> Void]

    func makeUIView(context: Context) -> PriorityKeysView {
        PriorityKeysView()
    }

    func updateUIView(_ view: PriorityKeysView, context: Context) {
        view.actions = actions
        view.install()
    }

    static func dismantleUIView(_ view: PriorityKeysView, coordinator: ()) {
        view.uninstall()
    }
}

final class PriorityKeysView: UIView {
    var actions: [PriorityKeys.Key: () -> Void] = [:]
    private var installed: [PriorityKeys.Key: UIKeyCommand] = [:]
    private weak var host: UIViewController?
    /// Every view with keys installed, for the application to find the one a command is
    /// from (`UIApplication.performPriorityKey`).
    static let live = NSHashTable<PriorityKeysView>.weakObjects()

    override func didMoveToWindow() {
        super.didMoveToWindow()
        install()
    }

    /// Puts the keys with an action on the root view controller, and takes the rest off.
    func install() {
        let root = window?.rootViewController
        if root !== host { uninstall() }
        guard let root else { return }
        host = root
        Self.live.add(self)
        for (key, command) in installed where actions[key] == nil {
            root.removeKeyCommand(command)
            installed[key] = nil
        }
        for key in actions.keys where installed[key] == nil {
            let command = UIKeyCommand(
                input: key.input, modifierFlags: key.modifiers, action: #selector(UIApplication.performPriorityKey(_:))
            )
            command.wantsPriorityOverSystemBehavior = true
            root.addKeyCommand(command)
            installed[key] = command
        }
    }

    func uninstall() {
        for command in installed.values { host?.removeKeyCommand(command) }
        installed = [:]
        host = nil
        Self.live.remove(self)
    }

    /// Runs the command's action, when the command is one of this view's.
    func perform(_ command: UIKeyCommand) -> Bool {
        // UIKit hands the action a copy of the command: found by its key, not itself.
        guard let input = command.input, installed[.init(input: input, modifiers: command.modifierFlags)] != nil,
              let action = actions[.init(input: input, modifiers: command.modifierFlags)] else { return false }
        action()
        return true
    }
}

extension UIApplication {
    /// Where `PriorityKeys`' commands go: the application ends every responder chain.
    @objc func performPriorityKey(_ command: UIKeyCommand) {
        for view in PriorityKeysView.live.allObjects where view.perform(command) { return }
    }
}
