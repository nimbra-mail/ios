import SwiftUI
import UIKit

/// Centered text that wraps where the line runs out, as Figma wraps it. SwiftUI's `Text`
/// keeps a last word from standing alone and pulls one down with it, so a line can end a
/// word early (01 · Welcome on the iPad: "…stays on this iPad, / encrypted.").
struct PlainWrapText: UIViewRepresentable {
    let text: String
    let style: NimbraTextStyle
    let color: Color

    func makeUIView(context: Context) -> UILabel {
        let label = UILabel()
        label.numberOfLines = 0
        label.lineBreakStrategy = []
        label.adjustsFontForContentSizeCategory = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    func updateUIView(_ label: UILabel, context: Context) {
        let metrics = UIFontMetrics(forTextStyle: style.relativeTo.uiTextStyle)
        let base = UIFont(name: style.fontName, size: style.size) ?? .systemFont(ofSize: style.size)
        let font = metrics.scaledFont(for: base, compatibleWith: label.traitCollection)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakStrategy = []
        let lineHeight = metrics.scaledValue(for: style.lineHeight, compatibleWith: label.traitCollection)
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: font,
            .kern: style.tracking,
            .foregroundColor: UIColor(color),
            .paragraphStyle: paragraph,
        ])
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView label: UILabel, context: Context) -> CGSize? {
        let width = proposal.width ?? .greatestFiniteMagnitude
        let size = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: proposal.width ?? size.width, height: size.height)
    }
}

extension Font.TextStyle {
    /// The same style, for UIKit.
    var uiTextStyle: UIFont.TextStyle {
        switch self {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }
}
