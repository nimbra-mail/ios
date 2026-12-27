import Foundation
import NaturalLanguage

/// A mail's subject in words to tap, for a filter made from it: those picked are side by side
/// and make one value, the subject's own text from the first to the last, so the filter finds
/// it as it was written.
nonisolated struct SubjectWords: Equatable, Sendable {
    /// The subject without its reply and forward marks ("Re:", "Fwd:").
    let subject: String
    /// Where each word is in `subject`, without the punctuation around it. A quotation mark
    /// ends one, as a space does: a search cannot have it in a value.
    private let ranges: [Range<String.Index>]

    init(_ subject: String) {
        let topic = RelatedMail.topic(subject.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        self.subject = topic
        let runs = topic.split { $0 == " " || $0 == "\"" }.map { $0.startIndex..<$0.endIndex }
        ranges = runs
            .flatMap { Self.isUnspaced(topic[$0]) ? Self.words(in: topic, $0) : [$0] }
            .compactMap { Self.bare($0, in: topic) }
    }

    var words: [String] { ranges.map { String(subject[$0]) } }
    var isEmpty: Bool { ranges.isEmpty }

    /// The words from one to another, as the subject has them.
    func text(_ picked: ClosedRange<Int>) -> String {
        String(subject[ranges[picked.lowerBound].lowerBound..<ranges[picked.upperBound].upperBound])
    }

    /// The words one of a line's values is, whatever its case.
    func picked(in values: [String]) -> ClosedRange<Int>? {
        for value in values {
            for first in ranges.indices {
                if let last = ranges.indices[first...].first(where: { text(first...$0).caseInsensitiveCompare(value.replacing("\"", with: "")) == .orderedSame }) {
                    return first...last
                }
            }
        }
        return nil
    }

    /// The words picked once `word` is tapped. One outside takes all up to it; an end leaves;
    /// one inside is then the only one.
    static func tapping(_ word: Int, in picked: ClosedRange<Int>?) -> ClosedRange<Int>? {
        guard let picked else { return word...word }
        if word < picked.lowerBound { return word...picked.upperBound }
        if word > picked.upperBound { return picked.lowerBound...word }
        if picked.count == 1 { return nil }
        if word == picked.lowerBound { return (word + 1)...picked.upperBound }
        if word == picked.upperBound { return picked.lowerBound...(word - 1) }
        return word...word
    }

    /// The Subject line's values once `word` is tapped: the words picked are one value, in the
    /// place of the one they were. With a quotation mark between them they could not be found:
    /// the word tapped is then the only one.
    func tapping(_ word: Int, values: [String]) -> [String] {
        let before = picked(in: values)
        let after = Self.tapping(word, in: before)
            .map { text($0).contains("\"") ? word...word : $0 }
            .map(text)
        guard let before, let at = values.firstIndex(where: { $0.caseInsensitiveCompare(text(before)) == .orderedSame }) else {
            return values + [after].compactMap(\.self)
        }
        var values = values
        values.replaceSubrange(at...at, with: [after].compactMap(\.self))
        return values
    }

    /// Whether its script puts no space between words (Chinese, Japanese, Thai and others).
    private static func isUnspaced(_ text: Substring) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x0E00...0x0EFF, 0x1000...0x109F, 0x1780...0x17FF, 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x3FFFF: true
            default: false
            }
        }
    }

    /// The words of a run without spaces, as the system finds them.
    private static func words(in text: String, _ range: Range<String.Index>) -> [Range<String.Index>] {
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = text
        return tokenizer.tokens(for: range)
    }

    /// The word without the punctuation around it; nil when it is nothing else.
    private static func bare(_ range: Range<String.Index>, in text: String) -> Range<String.Index>? {
        let isWord: (Character) -> Bool = { !$0.isPunctuation && !$0.isWhitespace && !"<>|~`^".contains($0) }
        guard let first = text[range].firstIndex(where: isWord), let last = text[range].lastIndex(where: isWord) else { return nil }
        return first..<text.index(after: last)
    }
}
