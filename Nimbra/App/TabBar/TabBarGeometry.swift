import Foundation

/// A piece of the bar from side to side, measured from the side reading starts on: from the
/// left, or from the right in a right-to-left language (`mirrored`).
nonisolated struct BarSpan: Equatable, Sendable {
    var x: CGFloat
    var width: CGFloat

    var mid: CGFloat { x + width / 2 }
    var end: CGFloat { x + width }

    /// Where it is from the left of `container` when reading starts on the right.
    func mirrored(in container: CGFloat) -> BarSpan {
        BarSpan(x: container - x - width, width: width)
    }

    /// Between this and `other`: a spring takes `progress` a little past 0 and 1.
    func moved(to other: BarSpan, _ progress: CGFloat) -> BarSpan {
        BarSpan(x: x + (other.x - x) * progress, width: max(0, width + (other.width - width) * progress))
    }
}

/// Where the phone's bar puts its two shapes and the tabs, for how far it is open: 0, the
/// tabs beside the round Space button; 1, the tabs folded into the open one's icon beside
/// the row of Spaces.
nonisolated struct TabBarGeometry: Equatable, Sendable {
    /// Both shapes' height, and the round ones' width: the system bar's.
    static let height: CGFloat = 62
    /// Between the two shapes.
    static let gap: CGFloat = 8
    /// From the screen's sides.
    static let margin: CGFloat = 20
    /// From the screen's bottom edge, where iOS floats its own bar.
    static let bottomGap: CGFloat = 21
    /// Around what is inside a shape: the open tab's highlight, the Space button's wash.
    static let inset: CGFloat = 4
    /// The tabs without Spaces, as wide as the system's pill was.
    static let soloWidth: CGFloat = 280

    /// The bar's width, inside its margins.
    let width: CGFloat
    let hasSpaces: Bool

    /// The pages' room under them: the bar and its gap, less the safe area they have
    /// already.
    static func room(safeArea: CGFloat) -> CGFloat {
        max(0, bottomGap + height - safeArea)
    }

    /// The tabs' shape.
    func tabs(_ progress: CGFloat) -> BarSpan {
        guard hasSpaces else {
            let solo = min(width, Self.soloWidth)
            return BarSpan(x: (width - solo) / 2, width: max(0, solo))
        }
        let whole = BarSpan(x: 0, width: max(Self.height, width - Self.height - Self.gap))
        return whole.moved(to: BarSpan(x: 0, width: Self.height), progress)
    }

    /// The Spaces' shape: what the tabs leave.
    func spaces(_ progress: CGFloat) -> BarSpan {
        let start = tabs(progress).end + Self.gap
        return BarSpan(x: start, width: max(0, width - start))
    }

    /// The tab at `index` of `count`, in the tabs' shape: side by side, then all folded
    /// into the circle, the open one's icon in its middle.
    func tab(_ index: Int, of count: Int, _ progress: CGFloat) -> BarSpan {
        slot(CGFloat(index), of: count).moved(to: BarSpan(x: 0, width: Self.height), progress)
    }

    /// The open tab's highlight; `index` is between two tabs while it slides.
    func highlight(_ index: CGFloat, of count: Int, _ progress: CGFloat) -> BarSpan {
        slot(index, of: count).moved(to: Self.circle, progress)
    }

    // MARK: The folder button

    /// Search and Compose, beside the folder's name.
    static let actionWidth: CGFloat = 52

    /// The folder button, in the tabs' shape: what Search and Compose leave, then the circle.
    func folderPill(_ progress: CGFloat) -> BarSpan {
        let width = max(Self.actionWidth, tabs(0).width - 2 * Self.inset - 2 * Self.actionWidth)
        return BarSpan(x: Self.inset, width: width).moved(to: BarSpan(x: 0, width: Self.height), progress)
    }

    /// Search (0) and Compose (1), at the shape's end.
    func folderAction(_ index: Int, _ progress: CGFloat) -> BarSpan {
        let x = tabs(0).width - Self.inset - CGFloat(2 - index) * Self.actionWidth
        return BarSpan(x: x, width: Self.actionWidth).moved(to: BarSpan(x: 0, width: Self.height), progress)
    }

    /// The highlight or the wash filling a round shape.
    static let circle = BarSpan(x: inset, width: height - 2 * inset)

    private func slot(_ index: CGFloat, of count: Int) -> BarSpan {
        let each = (tabs(0).width - 2 * Self.inset) / CGFloat(max(count, 1))
        return BarSpan(x: Self.inset + each * index, width: each)
    }

    // MARK: Fading

    /// Labels and the other tabs: gone in the first half of opening.
    static func early(_ progress: CGFloat) -> CGFloat { unit(1 - progress * 1.9) }
    /// The Spaces: in over the second half.
    static func late(_ progress: CGFloat) -> CGFloat { unit(1 - (1 - progress) * 1.9) }
    static func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }
}

/// The open row of Spaces: a glyph for each, the named one wider, from where reading starts,
/// and + after the last, at the far end when that is where the round button was.
nonisolated struct SpaceRow: Equatable, Sendable {
    enum Target: Hashable, Sendable {
        case space(Int)
        case add
    }

    /// A Space's glyph alone, and +.
    static let itemWidth: CGFloat = 44
    static let itemGap: CGFloat = 4
    /// Before the first Space.
    static let inset: CGFloat = 4
    /// + and the room after it, at the row's end.
    static let addWidth: CGFloat = itemWidth + inset
    /// The named Space at most; a longer name ends in "…".
    static let longestItem: CGFloat = 168
    /// From the item's start to its glyph, once named, and to the middle of it.
    static let nameLead: CGFloat = 14
    static let glyphMid: CGFloat = 25
    /// From the item's start to its name, and after it.
    static let nameStart: CGFloat = 44
    static let nameEnd: CGFloat = 18
    /// A name cut shorter than this is left out.
    static let shortestName: CGFloat = 50
    /// How much of an edge fades when there are more Spaces behind it.
    static let edgeFade: CGFloat = 29
    /// A finger this near an end of the row scrolls it.
    static let edgeZone: CGFloat = 34
    /// A finger this far above the bar picks nothing.
    static let cancelDistance: CGFloat = 70

    /// Each Space's place, before scrolling.
    let items: [BarSpan]
    /// The part of the row the Spaces scroll in: all but +.
    let view: CGFloat
    /// How far the row scrolls; 0 when every Space fits.
    let limit: CGFloat
    /// Where + starts: past what they scroll in, or right after the last Space.
    let add: CGFloat

    /// `names` are the names' widths, uncapped; `named` is the Space showing its own. They
    /// start where reading does, as the accounts over them. `addAtEnd`: + is at the row's far
    /// end, where the round button was, also when the Spaces leave room before it. `makesRoom`:
    /// the name takes only what the other Spaces leave, or is left out, so that none of them
    /// is pushed out of view.
    init(names: [CGFloat], named: Int, view: CGFloat, addAtEnd: Bool = true, makesRoom: Bool = false) {
        let glyphs = Self.inset + CGFloat(names.count) * (Self.itemWidth + Self.itemGap)
        let left = view - glyphs + Self.itemWidth
        var next = Self.inset
        var items: [BarSpan] = []
        for (index, name) in names.enumerated() {
            var width = Self.itemWidth
            if index == named {
                width = Self.namedWidth(name, view: view)
                // More Spaces than fit without names scroll anyway.
                if makesRoom, glyphs <= view, width > left {
                    width = left >= Self.nameStart + Self.shortestName + Self.nameEnd ? left : Self.itemWidth
                }
            }
            items.append(BarSpan(x: next, width: width))
            next += width + Self.itemGap
        }
        self.items = items
        self.view = max(0, view)
        limit = max(0, next - max(0, view))
        add = addAtEnd ? max(0, view) : min(max(0, view), next)
    }

    /// A Space with its name: whole, unless it is too long or would hide the Space beside it.
    static func namedWidth(_ name: CGFloat, view: CGFloat) -> CGFloat {
        let most = min(longestItem, view - 2 * inset - itemGap - itemWidth)
        return max(itemWidth, min(nameStart + name + nameEnd, most))
    }

    /// The room a name has in its item.
    static func nameWidth(_ name: CGFloat, view: CGFloat) -> CGFloat {
        max(0, namedWidth(name, view: view) - nameStart - nameEnd)
    }

    /// A Space's place in the row: from the round button, where they all start.
    static func item(_ open: BarSpan, scroll: CGFloat, _ progress: CGFloat) -> BarSpan {
        BarSpan(x: 0, width: TabBarGeometry.height)
            .moved(to: BarSpan(x: open.x - scroll, width: open.width), progress)
    }

    /// The wash behind the named Space, from the round button's.
    static func wash(_ open: BarSpan, scroll: CGFloat, _ progress: CGFloat) -> BarSpan {
        TabBarGeometry.circle.moved(to: BarSpan(x: open.x - scroll, width: open.width), progress)
    }

    /// The scroll that puts a Space in the middle, or as near as the row's ends let it.
    func centring(_ index: Int) -> CGFloat {
        guard items.indices.contains(index) else { return 0 }
        return min(limit, max(0, items[index].mid - view / 2))
    }

    /// What is under a finger at `x` in the row, `y` under the bar's top; nil well above it.
    func target(x: CGFloat, y: CGFloat, scroll: CGFloat) -> Target? {
        guard y >= -Self.cancelDistance else { return nil }
        if x > add { return .add }
        let nearest = items.indices.min { abs(items[$0].mid - scroll - x) < abs(items[$1].mid - scroll - x) }
        return nearest.map { .space($0) }
    }

    /// How fast (points a second) the row scrolls by itself under a finger resting at `x`:
    /// faster nearer the end, 0 elsewhere and with nothing more that way.
    func edgeSpeed(x: CGFloat, scroll: CGFloat) -> CGFloat {
        if x < Self.edgeZone, scroll > 0 { return -min(Self.edgeZone - x, 2 * Self.edgeZone) * 26 }
        if x > view - Self.edgeZone, x <= view, scroll < limit { return (x - view + Self.edgeZone) * 26 }
        return 0
    }
}

/// The accounts of the Space shown in a panel over the open row, in the same glass: every
/// account over the Spaces, then each one going up. More than fit scroll.
nonisolated enum AccountStorey {
    static let rowHeight: CGFloat = 46
    static let picture: CGFloat = 34
    /// Around the rows, and over the last one.
    static let inset: CGFloat = 7
    /// Between them and the Spaces.
    static let gap: CGFloat = 4
    /// Half a row shows that there are more.
    static let mostRows: CGFloat = 6.5

    /// Its height for `rows`, in the room `above` the bar.
    static func height(rows: Int, above: CGFloat) -> CGFloat {
        max(0, min(min(CGFloat(rows), mostRows) * rowHeight + inset + gap, above))
    }

    static func scrolls(rows: Int, above: CGFloat) -> Bool {
        CGFloat(rows) * rowHeight + inset + gap > height(rows: rows, above: above)
    }
}

/// The accounts rising from the round button, one row each: every account over the button
/// itself, then each one going up.
nonisolated struct AccountColumn: Equatable, Sendable {
    /// Around the rows.
    static let inset: CGFloat = 6
    static let tallestRow: CGFloat = 50
    static let shortestRow: CGFloat = 30
    /// From the picture to the name, and before the name.
    static let gap: CGFloat = 12
    static let lead: CGFloat = 18
    /// A finger this far beside or above the column picks nothing.
    static let slack: CGFloat = 44

    let stops: Int
    let width: CGFloat
    let rowHeight: CGFloat

    /// `name` is the longest name's width, `container` the bar's, and `above` the room over
    /// the bar: with many accounts the rows get lower to fit in it.
    init(stops: Int, name: CGFloat, container: CGFloat, above: CGFloat) {
        self.stops = stops
        width = min(container, max(TabBarGeometry.height, Self.lead + name + Self.gap + TabBarGeometry.height))
        let fitting = (above + TabBarGeometry.height - 2 * Self.inset) / CGFloat(max(stops, 1))
        rowHeight = min(Self.tallestRow, max(Self.shortestRow, fitting))
    }

    var height: CGFloat { CGFloat(stops) * rowHeight + 2 * Self.inset }
    /// A picture's size, its middle over the button's.
    var picture: CGFloat { rowHeight - 12 }

    /// What is under a finger `inside` points in from the column's outer side, `y` under the
    /// bar's top.
    func stop(inside: CGFloat, y: CGFloat) -> Int? {
        let up = TabBarGeometry.height - Self.inset - y
        guard inside <= width + Self.slack, up <= CGFloat(stops) * rowHeight + Self.slack else { return nil }
        return min(stops - 1, max(0, Int((up / rowHeight).rounded(.down))))
    }
}
