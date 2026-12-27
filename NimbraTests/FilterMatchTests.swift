import Foundation
import NimbraCore
import Testing
@testable import Nimbra

/// What a filter looks for, between its page's lines and the engine's search, and the words
/// picked in a mail's subject.
@MainActor
struct FilterMatchTests {
    private typealias Line = FilterMatch.Line

    private func lines(_ query: String) -> [String] {
        FilterMatch(query: query).lines.map { "\($0.kind.rawValue): \($0.values.joined(separator: " | "))" }
    }

    // MARK: Writing

    @Test func aLinesValuesAreOrAndLinesAreAnd() {
        let match = FilterMatch(lines: [
            Line(kind: .from, values: ["ana@example.com", "example.org"]), Line(kind: .to, values: ["team"]),
            Line(kind: .subject, values: ["your order"]), Line(kind: .subject, values: ["may"]),
            Line(kind: .words, values: ["delivery", "on its way"]), Line(kind: .without, values: ["ad", "last chance"]), Line(kind: .attachment),
        ])
        #expect(match.query == "from:ana@example.com OR from:example.org to:team subject:\"your order\" subject:may delivery OR \"on its way\" -ad -\"last chance\" has:attachment")
    }

    @Test func whatIsTypedCountsBeforeItIsATag() {
        var line = Line(kind: .from, values: ["ana"], typed: " \"Ben  Ray\" OR ana ")
        #expect(line.query == "from:ana OR from:\"Ben Ray\"")
        line.keep()
        #expect(line.values == ["ana", "Ben Ray"])
        #expect(line.typed.isEmpty)
        #expect(FilterMatch.values("a@example.com, b@example.com,", for: .from) == ["a@example.com", "b@example.com"])
        #expect(FilterMatch.values("\"Ray, Ben\"", for: .from) == ["Ray, Ben"])
    }

    @Test func emptyLinesDoNotCount() {
        #expect(FilterMatch(lines: [Line(kind: .from), Line(kind: .subject, typed: "  "), Line(kind: .words, values: ["tea"])]).query == "tea")
        #expect(FilterMatch(lines: [Line(kind: .from)]).query.isEmpty)
    }

    @Test func whatWouldReadAsSearchIsQuotedAndSearchWordsAreLeftAlone() {
        #expect(Line(kind: .from, values: ["-ana", "OR", "in:x"]).query == "from:\"-ana\" OR from:\"OR\" OR from:\"in:x\"")
        #expect(Line(kind: .words, typed: "is:unread OR \"-20%\" OR note:this").query == "is:unread OR \"-20%\" OR note:this")
        #expect(Line(kind: .words, typed: "cc:\"Ana Ray\"").query == "cc:\"Ana Ray\"")
        #expect(Line(kind: .words, typed: "cc:\"Ana Ray").query == "cc:\"Ana Ray\"")
        #expect(Line(kind: .without, values: ["from:ana"]).query == "-\"from:ana\"")
    }

    @Test func aMinusTypedInHasTheWordsLeavesOut() {
        #expect(Line(kind: .words, typed: "-draft").query == "-draft")
        #expect(Line(kind: .words, typed: "tea OR -\"last chance\"").query == "tea OR -\"last chance\"")
        // Alone, it reads back as what mail must not have: the same search.
        #expect(lines("-draft") == ["without: draft"])
        #expect(lines("tea OR -draft") == ["words: tea | -draft"])
        // A minus on its own, or in quotes, is text.
        #expect(Line(kind: .words, typed: "- 5").query == "\"- 5\"")
        #expect(Line(kind: .words, typed: "-").query == "\"-\"")
        #expect(Line(kind: .words, typed: "\"-draft\"").query == "\"-draft\"")
        #expect(Line(kind: .subject, typed: "-draft").query == "subject:\"-draft\"")
    }

    // MARK: Reading

    @Test func eachGroupIsALineOfItsKind() {
        #expect(lines("from:ana@example.com OR from:Ben subject:\"your order\" subject:may to:me tea OR \"green tea\" -ad -\"last chance\" has:attachment") == [
            "from: ana@example.com | Ben", "subject: your order", "subject: may", "to: me", "words: tea | green tea", "without: ad | last chance", "attachment: ",
        ])
        #expect(lines("From:Ana AND SUBJECT:x") == ["from: Ana", "subject: x"])
        #expect(lines("from: \"\"").isEmpty)
    }

    @Test func whatFitsNoLineIsKeptAsItsWords() {
        #expect(lines("from:a OR subject:b") == ["words: from:a | subject:b"])
        #expect(lines("newer_than:7d in:x -from:x -has:attachment") == ["words: newer_than:7d", "words: in:x", "words: -from:x", "words: -has:attachment"])
        #expect(lines("since:15 March 2026 tea") == ["words: since:15 March 2026", "words: tea"])
        #expect(lines("since:2026 tea") == ["words: since:2026", "words: tea"])
        #expect(lines("a OR -b") == ["words: a | -b"])
        #expect(lines("\"from:ana\"") == ["words: \"from:ana\""])
    }

    @Test(arguments: [
        "from:ana@example.com", "from:@example.com", "to:team@example.com", "subject:invoice", "from:a OR from:b", "subject:\"your order\" OR subject:receipt",
        "subject:invoice subject:may", "tea OR \"green tea\"", "-ad", "-\"last chance\" -ad", "newer_than:7d", "in:x", "in:\"My folder\"",
        "from:a OR subject:b", "-from:x", "a OR -b", "subject:café from:José", "\"from:ana\"", "\"-20%\"", "since:15 March 2026 tea",
        "from:a has:attachment", "cc:\"Ana Ray\" OR bcc:ben", "is:unread category:promotions", "見積書 OR 請求書",
    ])
    func aSearchReadsBackTheSame(_ query: String) {
        #expect(FilterMatch(query: query).query == query)
    }

    @Test func aFilterLeftAsItWasKeepsItsOwnWords() {
        let account = Account(Fixture.gmail)
        let query = "has:attachment  From:ana -ad tea"
        let form = FilterForm(account: account, changing: MailFilter(id: "f", query: query, star: true))
        #expect(form.query == query)
        form.match.lines[0].values = []
        form.add(.to)
        #expect(form.query == query)
        form.match.lines[form.match.lines.count - 1].typed = "me"
        #expect(form.query == "has:attachment from:ana -ad tea to:me")
    }

    // MARK: The subject's words

    @Test func wordsPickedAreOnePhraseOfTheSubject() {
        let words = SubjectWords("Re: Fwd: Your order #42 has shipped, at last!")
        #expect(words.words == ["Your", "order", "42", "has", "shipped", "at", "last"])
        var values = words.tapping(4, values: ["other"])
        #expect(values == ["other", "shipped"])
        values = words.tapping(3, values: values)
        #expect(values == ["other", "has shipped"])
        // Up to a word further off, all between; punctuation inside stays.
        values = words.tapping(5, values: values)
        #expect(values == ["other", "has shipped, at"])
        values = words.tapping(1, values: values)
        #expect(values == ["other", "order #42 has shipped, at"])
        values = words.tapping(1, values: values)
        #expect(values == ["other", "42 has shipped, at"])
        values = words.tapping(5, values: values)
        #expect(values == ["other", "42 has shipped"])
        values = words.tapping(3, values: values)
        #expect(values == ["other", "has"])
        values = words.tapping(3, values: values)
        #expect(values == ["other"])
    }

    @Test func wordsPickedNeverCrossAQuotationMark() {
        let words = SubjectWords("Your 5\"screen \"big sale\" now")
        #expect(words.words == ["Your", "5", "screen", "big", "sale", "now"])
        #expect(words.tapping(1, values: ["Your"]) == ["Your 5"])
        // The search cannot have the mark: the word tapped is then the only one.
        #expect(words.tapping(2, values: ["Your 5"]) == ["screen"])
        #expect(words.tapping(3, values: ["other", "screen"]) == ["other", "big"])
        #expect(words.tapping(4, values: ["big"]) == ["big sale"])
        #expect(words.tapping(0, values: ["big sale"]) == ["Your"])
    }

    @Test func aSubjectWithoutSpacesIsSplitByItsLanguage() {
        let words = SubjectWords("請求書のお知らせ")
        #expect(words.words.count > 1)
        #expect(words.words.joined() == "請求書のお知らせ")
        #expect(words.text(0...(words.words.count - 1)) == "請求書のお知らせ")
        #expect(SubjectWords("Re: ").isEmpty)
        #expect(SubjectWords("***").isEmpty)
    }

    // MARK: In words

    @Test func aRowSaysWhatAFilterIs() {
        #expect(FilterWords.title("from:ana OR from:ben subject:invoice has:attachment \"green tea\" OR milk") == "From ana or ben, Subject invoice, Has an attachment, green tea or milk")
        let filter = MailFilter(id: "f", query: "x", archive: true, markRead: true, star: true, labelIds: ["L1", "gone"])
        #expect(FilterWords.does(filter, names: ["L1": "Finance"]) == "Skip the inbox, mark as read, star it, label Finance")
        #expect(FilterWords.does(MailFilter(id: "f", query: "x", moveTo: "L1"), names: ["L1": "Trips"]) == "Move to Trips")
        #expect(FilterWords.does(MailFilter(id: "f", query: "x", trash: true), names: [:]) == "Move to Trash")
    }
}
