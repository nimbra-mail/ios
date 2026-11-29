import Testing
@testable import Nimbra

/// Drafts show only what was written, as the Mac's `own_part` cuts it.
struct DraftPreviewTests {
    @Test func aReplyShowsWhatWasWrittenNotItsQuote() {
        let text = "Sounds good, see you then.\nLuan\n\nOn Fri, 27 Nov 2026 at 11:54, Kristina <kristina@example.com> wrote:\n> Lunch on Friday?"
        #expect(DraftPreview.ownPart(text) == "Sounds good, see you then.\nLuan")
        // Without a date the attribution has no "On ": the quote under it gives it away.
        #expect(DraftPreview.ownPart("Yes.\nKristina wrote:\n> Lunch?") == "Yes.")
    }

    @Test func aForwardOrAnOutlookQuoteIsCutToo() {
        #expect(DraftPreview.ownPart("FYI\n---------- Forwarded message ---------\nFrom: Ana") == "FYI")
        #expect(DraftPreview.ownPart("See below.\n-----Original Message-----\nFrom: Jonah") == "See below.")
    }

    @Test func aPreviewOnOneLineIsCutAtTheSameMarks() {
        #expect(DraftPreview.ownPart("Sounds good. On Fri, 27 Nov 2026 at 11:54, Kristina wrote: > Lunch?") == "Sounds good.")
        #expect(DraftPreview.ownPart("Yes. Kristina wrote: > Lunch?") == "Yes.")
    }

    @Test func aDraftWithNoQuoteIsUnchanged() {
        #expect(DraftPreview.ownPart("Hi Mira,\nThe deck is attached.") == "Hi Mira,\nThe deck is attached.")
        #expect(DraftPreview.ownPart("I wrote: three ideas") == "I wrote: three ideas")
        #expect(DraftPreview.ownPart("") == "")
    }
}
