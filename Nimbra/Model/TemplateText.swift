import Foundation
import SwiftUI

/// The words in a template's or a message's HTML: what a row shows under its name, and
/// whether anything is written.
nonisolated enum TemplateText {
    /// The text line by line, pictures left out.
    static func text(of html: String) -> String {
        // A picture's data is long, and says nothing here.
        let words = html.replacing(/<img\b[^>]*>/.ignoresCase(), with: "")
        return String(SignatureHTML.text(from: words, font: .body).text.characters)
    }

    /// The start of the message on one line: a list's items read as a sentence does.
    static func preview(of html: String) -> String {
        let listed = html
            .replacing(/([^\s>.,;:!?…])\s*<\/li>\s*(?=<li\b)/.ignoresCase()) { "\($0.output.1),</li>" }
            .replacing(/([^\s>.,;:!?…])\s*<\/li>\s*(?=<\/[uo]l>)/.ignoresCase()) { "\($0.output.1).</li>" }
        return oneLine(text(of: listed))
    }

    /// Whether something is written: words, or a picture.
    static func isWritten(_ html: String) -> Bool {
        hasPicture(html) || !text(of: html).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func hasPicture(_ html: String) -> Bool {
        html.contains("<img")
    }

    /// Spaces and line breaks run together, none at either end.
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
