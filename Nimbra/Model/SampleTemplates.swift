import Foundation
import NimbraCore

nonisolated extension SampleData {
    /// The sample's mail templates, in the order they were made.
    static let templates = [
        MailTemplate(
            id: "sample-template-thanks", name: "Thanks for the call", subject: "Thank you for your time",
            html: "<div>Thank you for your time today.</div><div>I’ll send the notes <b>before Friday</b>, with the two dates we talked about.</div>"
        ),
        MailTemplate(
            id: "sample-template-quote", name: "Quote follow-up", subject: "Your quote",
            html: "<div>I wanted to check that you received our quote.</div>"
                + "<div>It stays valid until the end of the month. Tell me if you would like to change anything.</div>"
        ),
        MailTemplate(
            id: "sample-template-notes", name: "Meeting notes", subject: "Notes from today",
            html: "<div>Here is what we decided:</div><ul><li>Launch on December 9</li><li>One more round of tests</li></ul>"
                + "<div>Tell me if I missed something.</div>"
        ),
        MailTemplate(
            id: "sample-template-studio", name: "Way to the studio", subject: "",
            html: "<div>The studio is five minutes from the station.</div>"
                + "<div><img src=\"data:image/png;base64,\(map)\" alt=\"\" width=\"210\" height=\"104\"></div>"
                + "<div>Ring the second bell and come up.</div>"
        ),
        MailTemplate(
            id: "sample-template-away", name: "Away this week", subject: "Away until Monday",
            html: "<div>I’m away until Monday and will answer when I’m back.</div>"
        ),
    ]

    /// A small drawn map (PNG): the way from the station to the studio.
    private static let map = """
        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
        """
}
