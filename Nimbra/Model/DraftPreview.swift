import Foundation

/// What a draft in Drafts shows: only what the user wrote, without the message it quotes,
/// as the Mac's `own_part` cuts it. The text kept, edited and sent never changes; this is
/// only what its row says.
nonisolated enum DraftPreview {
    /// `text` up to its quote: the first line that starts with ">", is "On … wrote:", is
    /// "X wrote:" followed by a quoted line, mentions "Forwarded message", or starts with
    /// "-----Original Message". A preview flattened to one line is cut at the same marks.
    /// Unchanged when no quote is found.
    static func ownPart(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        if lines.count > 1 {
            for (index, raw) in lines.enumerated() {
                let line = raw.trimmingCharacters(in: .whitespaces)
                let next = index + 1 < lines.count ? lines[index + 1].trimmingCharacters(in: .whitespaces) : ""
                if line.hasPrefix(">")
                    || (line.hasSuffix("wrote:") && (line.hasPrefix("On ") || next.hasPrefix(">")))
                    || line.contains("Forwarded message")
                    || line.hasPrefix("-----Original Message") {
                    return lines[..<index].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            return text
        }
        // One line, as a list's preview usually is: the earliest mark wins.
        let marks = [
            #"(^|\s)On\s.{1,300}?\swrote:"#,
            // "Kristina wrote: >": a name of up to four capitalised words, then the quote.
            #"(^|\s)\p{Lu}[^\s.!?]*(\s\p{Lu}[^\s.!?]*){0,3}\swrote:\s*>"#,
            #"-*\s*Forwarded message"#,
            #"-----Original Message"#,
            #"(^|\s)>\s"#,
        ]
        let cut = marks.compactMap { text.range(of: $0, options: .regularExpression)?.lowerBound }.min()
        guard let cut else { return text }
        return String(text[..<cut]).trimmingCharacters(in: .whitespaces)
    }
}
