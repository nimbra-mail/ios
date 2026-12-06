import Foundation

/// The labels folded in Mailboxes (the labels inside them hidden), kept over a relaunch as
/// one string (`@AppStorage("FoldedLabels")`): a line for each, its account and its name.
nonisolated enum LabelFolds {
    static let key = "FoldedLabels"

    static func isFolded(_ name: String, in account: Account.ID, _ stored: String) -> Bool {
        lines(stored).contains(line(name, account))
    }

    /// Folded, or open again.
    static func toggled(_ name: String, in account: Account.ID, _ stored: String) -> String {
        var all = lines(stored)
        let line = line(name, account)
        if let at = all.firstIndex(of: line) { all.remove(at: at) } else { all.append(line) }
        return all.joined(separator: "\n")
    }

    /// The folds of `old` and the labels inside it, under their new names.
    static func renamed(_ old: String, to new: String, in account: Account.ID, _ stored: String) -> String {
        lines(stored).map { line in
            let parts = line.split(separator: "\u{1}", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] == account, let moved = LabelTree.renamed(parts[1], from: old, to: new) else { return line }
            return Self.line(moved, account)
        }
        .joined(separator: "\n")
    }

    /// Whether a label is hidden: a label it is inside is folded.
    static func isHidden(_ node: LabelTree.Node, in account: Account.ID, among names: Set<String>, _ stored: String) -> Bool {
        let folded = lines(stored)
        var parent = node.parent
        while let name = parent {
            if folded.contains(line(name, account)) { return true }
            parent = LabelTree.parent(of: name, among: names)
        }
        return false
    }

    private static func line(_ name: String, _ account: Account.ID) -> String { "\(account)\u{1}\(name)" }

    private static func lines(_ stored: String) -> [String] {
        stored.split(separator: "\n").map(String.init)
    }
}
