import Testing
@testable import Nimbra

/// Labels as a tree, the same for every kind of account: a name is its path.
struct LabelTreeTests {
    private func labels(_ names: [String]) -> [MailLabel] {
        names.enumerated().map { MailLabel(id: "L\($0.offset)", name: $0.element, index: $0.offset) }
    }

    @Test func aParentComesJustBeforeTheLabelsInsideIt() {
        let tree = LabelTree.nodes(labels(["Travel", "Finance/Taxes", "Finance", "Finance Old", "Finance/Investing", "Finance/Investing/Bonds"]))
        #expect(tree.map(\.own) == ["Finance", "Investing", "Bonds", "Taxes", "Finance Old", "Travel"])
        #expect(tree.map(\.depth) == [0, 1, 2, 1, 0, 0])
        #expect(tree.map(\.hasInside) == [true, true, false, false, false, false])
        #expect(tree[2].parent == "Finance/Investing")
        // A label shares the tint of the label at the top it is in.
        #expect(tree.prefix(4).allSatisfy { $0.tintIndex == 0 })
        #expect(tree[4].tintIndex == 1)
        #expect(tree[5].tintIndex == 2)
    }

    @Test func aLabelUnderANameThatIsNoLabelStaysAtTheTop() {
        let tree = LabelTree.nodes(labels(["Travel/2026"]))
        #expect(tree.first?.depth == 0)
        #expect(tree.first?.own == "Travel/2026")
    }

    @Test func aLabelCannotGoInsideItself() {
        let tree = LabelTree.nodes(labels(["Finance", "Finance/Investing", "Finance/Investing/Bonds", "Finance/Taxes"]), leaving: "Finance/Investing")
        #expect(tree.map(\.label.name) == ["Finance", "Finance/Taxes"])
    }

    @Test func theLabelsInsideMoveAlong() {
        #expect(LabelTree.renamed("Finance", from: "Finance", to: "Money/Finance") == "Money/Finance")
        #expect(LabelTree.renamed("Finance/Investing/Bonds", from: "Finance", to: "Money") == "Money/Investing/Bonds")
        #expect(LabelTree.renamed("Finance Old", from: "Finance", to: "Money") == nil)
        #expect(LabelTree.shown("Finance/Investing") == "Finance / Investing")
    }

    @Test func foldsHideTheLabelsInsideAndFollowARename() {
        let all = labels(["Finance", "Finance/Investing", "Finance/Investing/Bonds", "Travel"])
        let names = Set(all.map(\.name))
        var folds = LabelFolds.toggled("Finance", in: "a1", "")
        let tree = LabelTree.nodes(all)
        let hidden = tree.filter { LabelFolds.isHidden($0, in: "a1", among: names, folds) }.map(\.label.name)
        #expect(hidden == ["Finance/Investing", "Finance/Investing/Bonds"])
        // Another account's fold is its own.
        #expect(!tree.contains { LabelFolds.isHidden($0, in: "a2", among: names, folds) })

        folds = LabelFolds.renamed("Finance", to: "Money", in: "a1", folds)
        #expect(LabelFolds.isFolded("Money", in: "a1", folds))
        #expect(!LabelFolds.isFolded("Finance", in: "a1", folds))
        folds = LabelFolds.toggled("Money", in: "a1", folds)
        #expect(folds.isEmpty)
    }
}
