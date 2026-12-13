import Foundation
import SwiftUI

/// An account's labels as a tree, as the Mac's sidebar has it: a label's name is its path
/// ("Finance/Investing") on every kind of account, and a label is inside the nearest label
/// its name starts with, then "/".
nonisolated enum LabelTree {
    /// A label in the tree.
    struct Node: Identifiable, Hashable, Sendable {
        let label: MailLabel
        /// How far in it is: 0 at the top.
        let depth: Int
        /// Its own part of the name ("Investing"), the whole name at the top.
        let own: String
        /// The label it is inside, by name.
        let parent: String?
        /// Labels are inside it.
        let hasInside: Bool
        /// The place of the label at the top it is in, which picks its tint (a label shares
        /// its parent's).
        let tintIndex: Int
        /// The colour of the label at the top it is in (`#rrggbb`), which it shares when it
        /// has none of its own; nil for none.
        var topColor: String?

        var id: String { label.id }

        /// The tint of its tag: its own colour, else the top label's, else by the top
        /// label's place.
        @MainActor var tint: Color {
            Color(engineHex: label.color) ?? Color(engineHex: topColor) ?? MailLabel.tint(at: tintIndex)
        }
    }

    /// The tree, a parent just before the labels inside it. Without `leaving` and the
    /// labels inside it (the label being edited, which cannot go inside itself).
    static func nodes(_ labels: [MailLabel], leaving: String? = nil) -> [Node] {
        let kept = labels.filter { label in leaving.map { !isInside(label.name, of: $0, orIs: true) } ?? true }
        let names = Set(kept.map(\.name))
        let colors = Dictionary(kept.map { ($0.name, $0.color) }, uniquingKeysWith: { first, _ in first })
        // "/" before any other letter: "Finance/Taxes" right after "Finance", before "Finance Old".
        let sorted = kept.sorted { sortKey($0.name) < sortKey($1.name) }
        var tops: [String: Int] = [:]
        var topCount = 0
        return sorted.map { label in
            let parent = parent(of: label.name, among: names)
            var depth = 0
            var top = label.name
            var path = label.name
            while let cut = path.lastIndex(of: "/") {
                path = String(path[..<cut])
                if names.contains(path) {
                    depth += 1
                    top = path
                }
            }
            if depth == 0 {
                tops[label.name] = topCount
                topCount += 1
            }
            let own = parent.map { String(label.name.dropFirst($0.count + 1)) } ?? label.name
            let hasInside = names.contains { $0.hasPrefix(label.name + "/") }
            return Node(label: label, depth: depth, own: own, parent: parent, hasInside: hasInside, tintIndex: tops[top] ?? 0, topColor: colors[top] ?? nil)
        }
    }

    /// The label `name` is inside: the nearest of `names` its name starts with, then "/".
    static func parent(of name: String, among names: Set<String>) -> String? {
        var path = name
        while let cut = path.lastIndex(of: "/") {
            path = String(path[..<cut])
            if names.contains(path) { return path }
        }
        return nil
    }

    /// `name` is inside `parent` (or, with `orIs`, is it).
    static func isInside(_ name: String, of parent: String, orIs: Bool = false) -> Bool {
        (orIs && name == parent) || name.hasPrefix(parent + "/")
    }

    /// `name` once `old` is renamed to `new`: itself or a label inside it moved along; nil
    /// for any other.
    static func renamed(_ name: String, from old: String, to new: String) -> String? {
        if name == old { return new }
        guard name.hasPrefix(old + "/") else { return nil }
        return new + name.dropFirst(old.count)
    }

    /// A path as the sheet's subtitle shows it: "Finance / Investing".
    static func shown(_ path: String) -> String {
        path.split(separator: "/").joined(separator: " / ")
    }

    private static func sortKey(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: "/", with: "\u{0}")
    }
}
