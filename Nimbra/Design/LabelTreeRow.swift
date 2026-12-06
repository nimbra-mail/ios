import SwiftUI

/// The kit's Label Tree Row: a label in Mailboxes, set in by how far inside other labels it
/// is (22 pt a step), its own part of the name, the fold arrow after it when labels are
/// inside it (down while open, turned while folded), and its count.
struct LabelTreeRow: View {
    let node: LabelTree.Node
    var count = 0
    var isFolded = false
    var divider = true
    /// Folds it, or opens it again.
    let fold: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Icon(.tag).foregroundStyle(MailLabel.tint(at: node.tintIndex))
            Text(verbatim: node.own)
                .nimbraText(.body)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
            if node.hasInside {
                Button(action: fold) {
                    Icon(.down, size: 14)
                        .foregroundStyle(Color.textTertiary)
                        .rotationEffect(.degrees(isFolded ? -90 : 0))
                        .frame(width: 30, height: 30)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // A larger target than the arrow, without making the row taller or the
                // gap after the name wider.
                .padding(.horizontal, -8)
                .padding(.vertical, -5)
                .accessibilityHidden(true)
            }
            Spacer(minLength: 8)
            if count > 0 {
                Text(count, format: .number)
                    .nimbraText(.subhead)
                    .foregroundStyle(Color.textTertiary)
            }
        }
        .padding(.leading, 16 + 22 * CGFloat(node.depth))
        .padding(.trailing, 16)
        .padding(.vertical, 13)
        .frame(minHeight: 50)
        .contentShape(.rect)
        .overlay(alignment: .top) {
            if divider { Rectangle().fill(Color.borderSubtle).frame(height: 1) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(node.hasInside ? (isFolded ? Text("Folded") : Text("Open")) : Text(verbatim: ""))
        .accessibilityActions {
            if node.hasInside {
                Button(isFolded ? "Unfold" : "Fold", action: fold)
            }
        }
    }
}
